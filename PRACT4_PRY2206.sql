SHOW USER;
--Cree el usuario "PRY2206_P4" desde la cuenta admin
--Cree una nueva conexión a la base de datos llamada PRACT4_PRY2206 
--ejecute el script script_crea_pobla_tablas_bd_ALL_THE_BEST.sql para crear y poblar las tablas
--mostrar mensajes en la salida de DBMS
VARIABLE b_tramo_1 NUMBER;
VARIABLE b_tramo_2 NUMBER;
EXEC :b_tramo_1 := 700000;
EXEC :b_tramo_2 := 900000;
--mostrar mensajes en la salida de DBMS
SET SERVEROUTPUT ON;
--caso1
DECLARE
    -- creacion de varray
    TYPE t_puntos IS VARRAY(4) OF NUMBER;
    v_puntos t_puntos := t_puntos(250, 300, 550, 700);
    
    -- registros segun los parametros de la tabla
    reg_det DETALLE_PUNTOS_TARJETA_CATB%ROWTYPE;

    -- creacion del cursor SYS_REFCURSOR
    v_cur_trans SYS_REFCURSOR;

    -- cursor explicito para el resumen con parametros
    CURSOR c_resumen_final(p_anno NUMBER) IS
        SELECT TO_CHAR(fecha_transaccion, 'MMYYYY') as mes,
               SUM(CASE WHEN tipo_transaccion LIKE 'Compras%' THEN puntos_allthebest ELSE 0 END) as p_c,
               SUM(CASE WHEN tipo_transaccion LIKE 'Avance%' AND tipo_transaccion NOT LIKE 'Súper%' THEN puntos_allthebest ELSE 0 END) as p_a,
               SUM(CASE WHEN tipo_transaccion LIKE 'Súper%' THEN puntos_allthebest ELSE 0 END) as p_s
        FROM DETALLE_PUNTOS_TARJETA_CATB
        GROUP BY TO_CHAR(fecha_transaccion, 'MMYYYY');

    v_anno_proc       NUMBER := 2025; 
    v_pts_final       NUMBER;
    v_monto_anual     NUMBER;
    v_tipo_cli        NUMBER;
    v_cont_procesados NUMBER := 0;
    v_total_esperado  NUMBER := 0;

BEGIN
    -- truncar en tiempo de ejecucion
    EXECUTE IMMEDIATE 'TRUNCATE TABLE DETALLE_PUNTOS_TARJETA_CATB';
    EXECUTE IMMEDIATE 'TRUNCATE TABLE RESUMEN_PUNTOS_TARJETA_CATB';

    SELECT COUNT(*) INTO v_total_esperado FROM TRANSACCION_TARJETA_CLIENTE 
    WHERE EXTRACT(YEAR FROM fecha_transaccion) = v_anno_proc;

    -- llenado de detalle
    OPEN v_cur_trans FOR 
        SELECT c.numrun, c.dvrun, tc.nro_tarjeta, tt.nro_transaccion, 
               tt.fecha_transaccion, tp.nombre_tptran_tarjeta, tt.monto_transaccion, tp.cod_tptran_tarjeta
        FROM CLIENTE c
        JOIN TARJETA_CLIENTE tc ON c.numrun = tc.numrun
        JOIN TRANSACCION_TARJETA_CLIENTE tt ON tc.nro_tarjeta = tt.nro_tarjeta
        JOIN TIPO_TRANSACCION_TARJETA tp ON tt.cod_tptran_tarjeta = tp.cod_tptran_tarjeta
        WHERE EXTRACT(YEAR FROM tt.fecha_transaccion) = v_anno_proc;

    LOOP
        --procesado de las filas obtenidas
        FETCH v_cur_trans INTO reg_det.numrun, reg_det.dvrun, reg_det.nro_tarjeta, 
                               reg_det.nro_transaccion, reg_det.fecha_transaccion, 
                               reg_det.tipo_transaccion, reg_det.monto_transaccion, v_tipo_cli;
        EXIT WHEN v_cur_trans%NOTFOUND;

        v_pts_final := TRUNC(reg_det.monto_transaccion / 100000) * v_puntos(1);

        SELECT cod_tipo_cliente INTO v_tipo_cli FROM CLIENTE WHERE numrun = reg_det.numrun;
        
        IF v_tipo_cli IN (1, 2, 3, 4) THEN 
            SELECT NVL(SUM(monto_transaccion), 0) INTO v_monto_anual 
            FROM TRANSACCION_TARJETA_CLIENTE tt
            JOIN TARJETA_CLIENTE tc ON tt.nro_tarjeta = tc.nro_tarjeta
            WHERE tc.numrun = reg_det.numrun AND EXTRACT(YEAR FROM tt.fecha_transaccion) = v_anno_proc;

            -- uso de las variables bind para los montos
            IF v_monto_anual BETWEEN 500000 AND :b_tramo_1 THEN
                v_pts_final := v_pts_final + (TRUNC(reg_det.monto_transaccion / 100000) * v_puntos(2));
            ELSIF v_monto_anual BETWEEN (:b_tramo_1 + 1) AND :b_tramo_2 THEN
                v_pts_final := v_pts_final + (TRUNC(reg_det.monto_transaccion / 100000) * v_puntos(3));
            ELSIF v_monto_anual > :b_tramo_2 THEN
                v_pts_final := v_pts_final + (TRUNC(reg_det.monto_transaccion / 100000) * v_puntos(4));
            END IF;
        END IF;

        reg_det.puntos_allthebest := v_pts_final;
        INSERT INTO DETALLE_PUNTOS_TARJETA_CATB VALUES reg_det;
        v_cont_procesados := v_cont_procesados + 1;
    END LOOP;
    CLOSE v_cur_trans;

    -- insert de los montos base
    INSERT INTO RESUMEN_PUNTOS_TARJETA_CATB (mes_anno, monto_total_compras, total_puntos_compras, monto_total_avances, total_puntos_avances, monto_total_savances, total_puntos_savances)
    SELECT TO_CHAR(fecha_transaccion, 'MMYYYY'),
           SUM(CASE WHEN cod_tptran_tarjeta = 101 THEN monto_transaccion ELSE 0 END), 0,
           SUM(CASE WHEN cod_tptran_tarjeta = 102 THEN monto_transaccion ELSE 0 END), 0,
           SUM(CASE WHEN cod_tptran_tarjeta = 103 THEN monto_transaccion ELSE 0 END), 0
    FROM TRANSACCION_TARJETA_CLIENTE
    WHERE EXTRACT(YEAR FROM fecha_transaccion) = v_anno_proc
    GROUP BY TO_CHAR(fecha_transaccion, 'MMYYYY');

    -- manejo de las operaciones si esta todo bien "commit", pero si no, "rollback"
    IF v_cont_procesados = v_total_esperado AND v_total_esperado > 0 THEN
        COMMIT;
        
        -- actualiza datos usando el cursor
        FOR r IN c_resumen_final(v_anno_proc) LOOP
            UPDATE RESUMEN_PUNTOS_TARJETA_CATB 
            SET total_puntos_compras = r.p_c, 
                total_puntos_avances = r.p_a, 
                total_puntos_savances = r.p_s
            WHERE mes_anno = r.mes;
        END LOOP;
        COMMIT;
        DBMS_OUTPUT.PUT_LINE('PROCESO FINALIZADO EXITOSAMENTE.');
        DBMS_OUTPUT.PUT_LINE('registros insertados: ' || v_cont_procesados);
    ELSE
        ROLLBACK;
        DBMS_OUTPUT.PUT_LINE('ERROR: se esperaban ' || v_total_esperado || ' registros.');
    END IF;
END;
/
SELECT * FROM RESUMEN_PUNTOS_TARJETA_CATB ORDER BY mes_anno;
SELECT * FROM DETALLE_PUNTOS_TARJETA_CATB ORDER BY fecha_transaccion;


--caso 2

SET SERVEROUTPUT ON;

DECLARE
    -- cursor explicito para detalle
    CURSOR c_detalle(p_anio NUMBER) IS
        SELECT c.numrun, c.dvrun, tc.nro_tarjeta, tt.nro_transaccion, 
               tt.fecha_transaccion, tp.nombre_tptran_tarjeta, 
               tt.monto_total_transaccion -- monto con interes segun lo solicitado
        FROM CLIENTE c
        JOIN TARJETA_CLIENTE tc ON c.numrun = tc.numrun
        JOIN TRANSACCION_TARJETA_CLIENTE tt ON tc.nro_tarjeta = tt.nro_tarjeta
        JOIN TIPO_TRANSACCION_TARJETA tp ON tt.cod_tptran_tarjeta = tp.cod_tptran_tarjeta
        WHERE EXTRACT(YEAR FROM tt.fecha_transaccion) = p_anio
        AND tt.cod_tptran_tarjeta IN (102, 103)
        ORDER BY tt.fecha_transaccion ASC, c.numrun ASC;

    -- cursor explicito con parametros
    CURSOR c_resumen_param(p_mes_anno VARCHAR2, p_tipo VARCHAR2) IS
        SELECT SUM(monto_transaccion), SUM(aporte_sbif)
        FROM DETALLE_APORTE_SBIF
        WHERE TO_CHAR(fecha_transaccion, 'MMYYYY') = p_mes_anno
        AND tipo_transaccion = p_tipo;

    v_reg_det         DETALLE_APORTE_SBIF%ROWTYPE;
    
    v_anio_proc       NUMBER := 2026; 
    v_pct_aporte      NUMBER;
    v_cont_procesados NUMBER := 0;
    v_total_esperado  NUMBER := 0;
    
    v_sum_monto       NUMBER;
    v_sum_aporte      NUMBER;

BEGIN
    -- truncado de tablas en tiempo de ejecucion
    EXECUTE IMMEDIATE 'TRUNCATE TABLE DETALLE_APORTE_SBIF';
    EXECUTE IMMEDIATE 'TRUNCATE TABLE RESUMEN_APORTE_SBIF';

    -- contador para validar lo esperado
    SELECT COUNT(*) INTO v_total_esperado 
    FROM TRANSACCION_TARJETA_CLIENTE 
    WHERE EXTRACT(YEAR FROM fecha_transaccion) = v_anio_proc 
    AND cod_tptran_tarjeta IN (102, 103);

    -- procesar detalle
    FOR r IN c_detalle(v_anio_proc) LOOP
        --calculo usando la tabla TRAMO_APORTE_SBIF
        BEGIN
            SELECT (porc_aporte_sbif / 100) INTO v_pct_aporte
            FROM TRAMO_APORTE_SBIF
            WHERE r.monto_total_transaccion BETWEEN tramo_inf_av_sav AND tramo_sup_av_sav;
        EXCEPTION WHEN NO_DATA_FOUND THEN v_pct_aporte := 0;
        END;

        -- uso de las columnas de la tabla DETALLE_APORTE_SBIF
        v_reg_det.numrun := r.numrun;
        v_reg_det.dvrun := r.dvrun;
        v_reg_det.nro_tarjeta := r.nro_tarjeta;
        v_reg_det.nro_transaccion := r.nro_transaccion;
        v_reg_det.fecha_transaccion := r.fecha_transaccion;
        v_reg_det.tipo_transaccion := r.nombre_tptran_tarjeta;
        v_reg_det.monto_transaccion := r.monto_total_transaccion; 
        v_reg_det.aporte_sbif := ROUND(r.monto_total_transaccion * v_pct_aporte);

        INSERT INTO DETALLE_APORTE_SBIF VALUES v_reg_det;
        v_cont_procesados := v_cont_procesados + 1;
    END LOOP;

    -- presezamiento de los datos
    IF v_cont_procesados = v_total_esperado AND v_total_esperado > 0 THEN
        COMMIT; 
        
        FOR m IN (SELECT DISTINCT TO_CHAR(fecha_transaccion, 'MMYYYY') as mes, tipo_transaccion as tipo 
                  FROM DETALLE_APORTE_SBIF ORDER BY 1, 2) LOOP
            
            OPEN c_resumen_param(m.mes, m.tipo);
            FETCH c_resumen_param INTO v_sum_monto, v_sum_aporte;
            
            INSERT INTO RESUMEN_APORTE_SBIF (mes_anno, tipo_transaccion, monto_total_transacciones, aporte_total_abif)
            VALUES (m.mes, m.tipo, v_sum_monto, v_sum_aporte);
            
            CLOSE c_resumen_param;
        END LOOP;
        
        COMMIT;
        DBMS_OUTPUT.PUT_LINE('PROCESO SBIF FINALIZADO CON EXITO.');
        DBMS_OUTPUT.PUT_LINE('registros en detalle: ' || v_cont_procesados);
    ELSE
        ROLLBACK;
        DBMS_OUTPUT.PUT_LINE('ERROR: se esperaban ' || v_total_esperado || ' registros, se procesaron ' || v_cont_procesados);
    END IF;
END;
/

-- CONSULTAS FINALES (igual que Caso anterior)
SELECT * FROM DETALLE_APORTE_SBIF ORDER BY fecha_transaccion ASC, numrun ASC;
SELECT * FROM RESUMEN_APORTE_SBIF ORDER BY mes_anno ASC, tipo_transaccion ASC;