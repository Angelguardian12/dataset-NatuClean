"""
Entrenamiento / simulacion del modelo de prediccion de demanda NatuClean en Colab.
================================================================================
Usa el dataset exportado: database/dataset_ventas_semanales.csv

Que hace:
  1. Carga la serie temporal semanal por producto.
  2. Entrena UNA regresion lineal por producto (mismo modelo OLS que usa el PHP
     en model/m_chatbot.php::calcularPrediccionDemanda, pero con scikit-learn).
  3. Evalua con metricas (R2, MAE) usando train/test split temporal.
  4. Pronostica la demanda de la proxima semana y reproduce la logica de alertas
     (REABASTECER / EXCESO_INVENTARIO / STOCK_MUERTO).

En Colab:
  - Sube dataset_ventas_semanales.csv (menu Archivos) o monta Drive.
  - Ejecuta:  !pip install scikit-learn pandas matplotlib   (ya vienen en Colab)
  - %run entrenar_prediccion_colab.py   (o pega el contenido en una celda)

Nota: la "prediccion de demanda" del proyecto NO es una red neuronal; es una
regresion lineal por minimos cuadrados. "Entrenar" aqui = ajustar la recta a la
serie de cada producto. Por eso este script reproduce/valida fielmente lo que el
sistema hace en produccion (en PHP, sin librerias), y sirve para la defensa academica.
"""

import pandas as pd
import numpy as np
from sklearn.linear_model import LinearRegression
from sklearn.metrics import r2_score, mean_absolute_error

CSV = "dataset_ventas_semanales.csv"   # ajusta la ruta si la subes a otra carpeta

# Stock determinista (igual al fijado en dataset_completo.sql) para las alertas
STOCK = {1: 50, 2: 30, 3: 40, 4: 2, 8: 39, 9: 17, 10: 8, 11: 10, 12: 15}

df = pd.read_csv(CSV)
print(f"Filas cargadas: {len(df)}  | productos: {df['producto_id'].nunique()}\n")

resultados = []

for pid, g in df.sort_values("semana").groupby("producto_id"):
    nombre = g["nombre"].iloc[0]
    # El PHP agrupa por YEARWEEK: solo cuentan las semanas CON venta (qty > 0)
    serie = g.loc[g["cantidad"] > 0, "cantidad"].to_numpy(dtype=float)
    n = len(serie)

    if n < 2:
        resultados.append([pid, nombre, n, None, None, None, "estable", "STOCK_MUERTO"])
        continue

    X = np.arange(n).reshape(-1, 1)
    y = serie

    # --- Entrenamiento del modelo (ajuste OLS) ---
    modelo = LinearRegression().fit(X, y)
    pend = float(modelo.coef_[0])
    pred = max(0, int(round(modelo.predict([[n]])[0])))   # prox semana
    prom = round(float(y.mean()), 1)

    # --- Evaluacion (split temporal 70/30 si hay datos suficientes) ---
    if n >= 5:
        corte = max(2, int(n * 0.7))
        m_eval = LinearRegression().fit(X[:corte], y[:corte])
        y_hat = m_eval.predict(X[corte:])
        r2 = round(r2_score(y[corte:], y_hat), 3) if len(set(y[corte:])) > 1 else None
        mae = round(mean_absolute_error(y[corte:], y_hat), 2)
    else:
        r2, mae = None, None

    tend = "creciente" if pend > 0.5 else ("decreciente" if pend < -0.5 else "estable")

    stock = STOCK.get(pid, 0)
    alerta = ""
    if pred > 0 and stock < pred * 4:
        alerta = f"REABASTECER (reordenar {max(0, pred*8 - stock)})"
    elif pred < 2 and stock > prom * 20:
        alerta = "EXCESO_INVENTARIO"

    resultados.append([pid, nombre, n, prom, pred, tend, f"R2={r2} MAE={mae}", alerta])

cols = ["id", "producto", "n_sem", "prom/sem", "pred_prox", "tendencia", "metricas", "alerta"]
print(pd.DataFrame(resultados, columns=cols).to_string(index=False))

print("""
--------------------------------------------------------------------------------
Interpretacion:
  - pred_prox  : unidades estimadas para la proxima semana (salida del modelo).
  - tendencia  : signo de la pendiente de la recta ajustada.
  - alerta     : misma logica de negocio que el chatbot admin en produccion.
Este resultado debe coincidir con lo que muestra el chatbot del sistema PHP,
demostrando que el modelo entrenado en Colab y el de produccion son equivalentes.
""")
