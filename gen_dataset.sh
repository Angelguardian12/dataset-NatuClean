#!/usr/bin/env bash
set -euo pipefail
OUT="E:/Xampp/htdocs/NatuClean/database/dataset_completo.sql"
CSV="E:/Xampp/htdocs/NatuClean/database/dataset_ventas_semanales.csv"

declare -A PRECIO=( [1]=9.46 [2]=11.28 [3]=13.65 [4]=16.72 [8]=2.90 [9]=4.36 [10]=4.73 [11]=5.27 [12]=0.50 )
declare -A NOMBRE=( [1]="Limpiador Multiusos" [2]="Limpiador de Bano" [3]="Desengrasante" [4]="Pisos Madera" [8]="Jabon Natural" [9]="Jabon Liquido" [10]="Limpiador Citrico" [11]="Spray Multiusos" [12]="Escoba" )

declare -A PAT
PAT[1]="2 2 3 3 4 5 5 6 7 7 8 9"     # CRECIENTE  (stock 50: sin alerta)
PAT[2]="1 1 2 1 1 1 2 1 1 1 1 1"     # baja/plana -> EXCESO_INVENTARIO (stock 30)
PAT[3]="9 8 8 7 6 5 5 4 3 2 2 1"     # DECRECIENTE
PAT[4]="0 1 0 1 0 1 0 1 0 1 1 1"     # ESPORADICO (stock 2 -> REABASTECER)
PAT[8]="3 3 4 3 3 4 3 3 4 3 3 4"     # ESTABLE
PAT[9]="2 0 3 0 2 0 2 0 3 0 2 0"     # ESPORADICO/estable
PAT[10]="1 2 2 3 3 4 4 5 5 6 6 7"    # CRECIENTE (stock 8  -> REABASTECER)
PAT[11]="3 3 4 5 5 6 6 7 7 8 9 9"    # CRECIENTE (stock 10 -> REABASTECER)
PAT[12]="0 0 0 0 0 0 0 0 0 0 0 0"    # SIN VENTAS -> STOCK MUERTO

WEEKS=(2026-03-25 2026-04-01 2026-04-08 2026-04-15 2026-04-22 2026-04-29 2026-05-06 2026-05-13 2026-05-20 2026-05-27 2026-06-03 2026-06-10)
USERS=(4 5 9)
ORDER_PRODS=(1 2 3 4 8 9 10 11 12)

pid=3
did=3
PEDIDOS=""
DETALLES=""
echo "producto_id,nombre,semana,fecha_semana,cantidad" > "$CSV"

ui=0
for w in $(seq 0 11); do
  fecha="${WEEKS[$w]}"
  for prod in "${ORDER_PRODS[@]}"; do
    arr=(${PAT[$prod]})
    qty=${arr[$w]}
    echo "${prod},${NOMBRE[$prod]},$((w+1)),${fecha},${qty}" >> "$CSV"
    if [ "$qty" -gt 0 ]; then
      usr=${USERS[$((ui % 3))]}; ui=$((ui+1))
      hora=$(printf "%02d" $((9 + (prod % 8))))
      PEDIDOS+="($pid, $usr, '${fecha} ${hora}:00:00', 'entregado', 0, 'Direccion cliente $usr', '09${usr}0000000', ''),"$'\n'
      DETALLES+="($did, $pid, $prod, $qty, ${PRECIO[$prod]}, 0),"$'\n'
      did=$((did+1)); pid=$((pid+1))
    fi
  done
done

SEAS_PEDIDOS=""
SEAS_DETALLES=""
SEAS=(
"2025-12-15 4 1 4" "2025-12-15 4 10 6" "2025-12-20 5 8 5"
"2026-01-18 9 3 4" "2026-01-18 9 2 3" "2026-01-25 4 11 4"
"2026-02-14 5 1 3" "2026-02-14 5 10 5" "2026-02-22 9 8 4"
)
for row in "${SEAS[@]}"; do
  set -- $row
  fecha="$1"; usr="$2"; prod="$3"; qty="$4"
  SEAS_PEDIDOS+="($pid, $usr, '${fecha} 12:00:00', 'entregado', 0, 'Direccion cliente $usr', '09${usr}0000000', ''),"$'\n'
  SEAS_DETALLES+="($did, $pid, $prod, $qty, ${PRECIO[$prod]}, 0),"$'\n'
  did=$((did+1)); pid=$((pid+1))
done

NEXT_PID=$pid
NEXT_DID=$did
PEDIDOS="${PEDIDOS%,$'\n'}"
DETALLES="${DETALLES%,$'\n'}"
SEAS_PEDIDOS="${SEAS_PEDIDOS%,$'\n'}"
SEAS_DETALLES="${SEAS_DETALLES%,$'\n'}"

{
cat <<SQLEOF
-- =============================================================================
-- DATASET COMPLETO -- NatuClean: productos actualizados + historial de pedidos
-- Generado: 2026-06-16  |  Ventana de prediccion: ultimas 12 semanas
-- Re-ejecutable: borra los datos de prueba previos y los vuelve a crear.
-- Prerrequisito: tbl_promociones (promociones_update.sql) si usas promociones.
-- Consolida y reemplaza a chatbot_update.sql + dataset_pruebas.sql.
-- =============================================================================

USE natuclean;
SET FOREIGN_KEY_CHECKS = 0;

-- 0. Asegurar columna fecha_vencimiento (idempotente en MariaDB)
ALTER TABLE tbl_productos
  ADD COLUMN IF NOT EXISTS fecha_vencimiento DATE DEFAULT NULL AFTER tipo_producto;

-- 1. Limpiar datos de prueba previos (conserva pedidos originales 1 y 2)
DELETE FROM tbl_detalles_pedido WHERE pedido_id >= 3;
DELETE FROM tbl_pedidos        WHERE id >= 3;

-- =============================================================================
-- 2. COMPLETAR / CORREGIR CAMPOS DE TODOS LOS PRODUCTOS
-- =============================================================================
-- tipo_producto: estaba 'solido' por defecto en TODOS (dato faltante)
UPDATE tbl_productos SET tipo_producto='liquido' WHERE id IN (1,2,4,8,9,10,11);
UPDATE tbl_productos SET tipo_producto='gel'     WHERE id = 3;
UPDATE tbl_productos SET tipo_producto='solido'  WHERE id = 12;

-- Recargables (linea eco de recarga) + precio de recarga ~60% del precio
UPDATE tbl_productos SET es_recargable=1, precio_recarga=ROUND(precio*0.60,2) WHERE id IN (1,2,3,9,10,11);
UPDATE tbl_productos SET es_recargable=0, precio_recarga=0.00 WHERE id IN (4,8,12);

-- Stock minimo sano (estaba 0 y 1 en 11 y 12)
UPDATE tbl_productos SET stock_minimo=5 WHERE id = 11;
UPDATE tbl_productos SET stock_minimo=2 WHERE id = 12;

-- Stock DETERMINISTA para que cada rama del algoritmo sea reproducible.
-- (el stock real deriva con el uso; aqui lo fijamos a valores de prueba conocidos)
UPDATE tbl_productos SET stock = 50 WHERE id = 1;   -- creciente pero stock holgado -> sin alerta
UPDATE tbl_productos SET stock = 30 WHERE id = 2;   -- ventas bajas + stock alto  -> EXCESO_INVENTARIO
UPDATE tbl_productos SET stock = 40 WHERE id = 3;   -- decreciente
UPDATE tbl_productos SET stock = 2  WHERE id = 4;   -- stock critico -> REABASTECER
UPDATE tbl_productos SET stock = 39 WHERE id = 8;   -- estable
UPDATE tbl_productos SET stock = 17 WHERE id = 9;   -- estable, stock suficiente
UPDATE tbl_productos SET stock = 8  WHERE id = 10;  -- creciente + stock bajo -> REABASTECER
UPDATE tbl_productos SET stock = 10 WHERE id = 11;  -- creciente + stock bajo -> REABASTECER
UPDATE tbl_productos SET stock = 15 WHERE id = 12;  -- con stock pero SIN ventas -> STOCK MUERTO

-- Fechas de vencimiento -> alimentan promociones escalonadas por tier
UPDATE tbl_productos SET fecha_vencimiento = DATE_ADD(CURDATE(), INTERVAL 5   DAY) WHERE id = 8;
UPDATE tbl_productos SET fecha_vencimiento = DATE_ADD(CURDATE(), INTERVAL 11  DAY) WHERE id = 3;
UPDATE tbl_productos SET fecha_vencimiento = DATE_ADD(CURDATE(), INTERVAL 18  DAY) WHERE id = 2;
UPDATE tbl_productos SET fecha_vencimiento = DATE_ADD(CURDATE(), INTERVAL 25  DAY) WHERE id = 1;
UPDATE tbl_productos SET fecha_vencimiento = DATE_ADD(CURDATE(), INTERVAL 60  DAY) WHERE id = 10;
UPDATE tbl_productos SET fecha_vencimiento = DATE_ADD(CURDATE(), INTERVAL 90  DAY) WHERE id = 9;
UPDATE tbl_productos SET fecha_vencimiento = DATE_ADD(CURDATE(), INTERVAL 120 DAY) WHERE id = 11;
UPDATE tbl_productos SET fecha_vencimiento = DATE_ADD(CURDATE(), INTERVAL 200 DAY) WHERE id = 4;
UPDATE tbl_productos SET fecha_vencimiento = NULL WHERE id = 12;

-- =============================================================================
-- 3. HISTORIAL DE VENTAS -- 12 semanas (2026-03-25 -> 2026-06-10)
--   Cada producto demuestra una rama del algoritmo de prediccion:
--     P1  Multiusos    CRECIENTE   (stock 50  -> sin alerta)
--     P2  Bano         baja/plana  (stock 30  -> EXCESO_INVENTARIO)
--     P3  Desengrasante DECRECIENTE
--     P4  Pisos Madera ESPORADICO  (stock 2   -> REABASTECER)
--     P8  Jabon Natural ESTABLE
--     P9  Jabon Liquido ESPORADICO/estable
--     P10 Citrico      CRECIENTE   (stock 8   -> REABASTECER)
--     P11 Spray        CRECIENTE   (stock 10  -> REABASTECER)
--     P12 Escoba       SIN VENTAS  (-> STOCK MUERTO)
-- =============================================================================
INSERT INTO tbl_pedidos (id, usuario_id, fecha_pedido, estado, total, direccion_envio, telefono_contacto, notas) VALUES
${PEDIDOS};

INSERT INTO tbl_detalles_pedido (id, pedido_id, producto_id, cantidad, precio_unitario, subtotal) VALUES
${DETALLES};

-- =============================================================================
-- 4. BLOQUE ESTACIONAL -- dic 2025 - feb 2026 (para TVE / 12 meses)
-- =============================================================================
INSERT INTO tbl_pedidos (id, usuario_id, fecha_pedido, estado, total, direccion_envio, telefono_contacto, notas) VALUES
${SEAS_PEDIDOS};

INSERT INTO tbl_detalles_pedido (id, pedido_id, producto_id, cantidad, precio_unitario, subtotal) VALUES
${SEAS_DETALLES};

-- =============================================================================
-- 5. RECALCULAR subtotales y totales DESDE LA BD (sin aritmetica manual)
-- =============================================================================
UPDATE tbl_detalles_pedido SET subtotal = ROUND(cantidad * precio_unitario, 2);
UPDATE tbl_pedidos pe
SET total = (SELECT COALESCE(SUM(d.subtotal),0) FROM tbl_detalles_pedido d WHERE d.pedido_id = pe.id);

-- 6. Reajustar AUTO_INCREMENT
ALTER TABLE tbl_pedidos         AUTO_INCREMENT = ${NEXT_PID};
ALTER TABLE tbl_detalles_pedido AUTO_INCREMENT = ${NEXT_DID};

SET FOREIGN_KEY_CHECKS = 1;

-- =============================================================================
-- 7. VERIFICACION
-- =============================================================================
-- SELECT id,nombre,tipo_producto,es_recargable,precio_recarga,stock,stock_minimo,fecha_vencimiento FROM tbl_productos ORDER BY id;
-- SELECT d.producto_id, YEARWEEK(pe.fecha_pedido,1) yw, SUM(d.cantidad) u
-- FROM tbl_detalles_pedido d JOIN tbl_pedidos pe ON d.pedido_id=pe.id
-- WHERE pe.estado!='cancelado' AND pe.fecha_pedido>=DATE_SUB(CURDATE(),INTERVAL 12 WEEK)
-- GROUP BY d.producto_id, yw ORDER BY d.producto_id, yw;
SQLEOF
} > "$OUT"

echo "OK pedidos_hasta=$((NEXT_PID-1)) detalles_hasta=$((NEXT_DID-1))"
