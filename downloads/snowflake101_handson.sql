-- =====================================================================
-- Snowflake 101 Hands-on: 스노우플레이크에서 데이터 활용하기
-- 한 문장씩 커서를 두고 Ctrl(⌘) + Enter로 실행하세요.
-- 실행 전 오른쪽 위에서 Role과 Warehouse를 승인된 값으로 선택합니다.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 0. 데이터 객체와 계층
-- ---------------------------------------------------------------------
USE WAREHOUSE COMPUTE_WH;

SELECT *
FROM DATA_DB.RAW.AMAZON_INBOUND
LIMIT 10;

-- ---------------------------------------------------------------------
-- 1. 데이터 찾기
-- ---------------------------------------------------------------------
-- 1. 어떤 Database가 있나
SHOW DATABASES;

-- 2. Database 안의 Schema
SHOW SCHEMAS IN DATABASE DATA_DB;

-- 3. Schema 안의 Table
SHOW TABLES IN SCHEMA DATA_DB.RAW;

-- 4. 컬럼과 데이터 타입
DESCRIBE TABLE DATA_DB.RAW.AMAZON_INBOUND;

-- 5. 지금 내 세션 확인
SELECT CURRENT_USER(), CURRENT_ROLE(), CURRENT_WAREHOUSE();

-- ---------------------------------------------------------------------
-- 2. SQL 기초와 실습 1
-- ---------------------------------------------------------------------
SELECT * FROM DATA_DB.RAW.AMAZON_INBOUND LIMIT 10;

-- 실습 1-1: AA000018의 재고 기록만 뽑기
SELECT item_cd, item_nm, zone_code, zone_stock, snap_date
FROM DATA_DB.RAW.ERP_STOCK_SNAP
WHERE item_cd = 'AA000018'
LIMIT 100;

-- 실습 1-2: 특정 날짜의 재고 기록만 뽑기
SELECT item_cd, item_nm, zone_code, zone_stock, snap_date
FROM DATA_DB.RAW.ERP_STOCK_SNAP
WHERE snap_date >= '2024-10-01' AND snap_date <= '2024-10-02'
LIMIT 100;

-- ---------------------------------------------------------------------
-- 3. 집계와 실습 2
-- ---------------------------------------------------------------------
-- 실습 2-1: AA000018의 재고 합계
SELECT item_cd, SUM(zone_stock)
FROM DATA_DB.RAW.ERP_STOCK_SNAP
WHERE item_cd = 'AA000018'
GROUP BY item_cd
LIMIT 100;

-- 실습 2-1: AA000018의 날짜별 재고 합계 (결과에서 Chart / Pivot 실습)
SELECT snap_date, item_cd, SUM(zone_stock)
FROM DATA_DB.RAW.ERP_STOCK_SNAP
WHERE item_cd = 'AA000018'
GROUP BY snap_date, item_cd
LIMIT 100;

-- ---------------------------------------------------------------------
-- 4. CASE·함수와 실습 3
-- ---------------------------------------------------------------------
-- 실습 3-1: 재고량 기준으로 분류하기
SELECT
    item_cd,
    SUM(zone_stock) AS "재고량",
    CASE
        WHEN zone_stock IS NULL THEN '수량미확인'
        WHEN zone_stock > 0 THEN '재고있음'
        WHEN zone_stock = 0 THEN '재고없음'
        ELSE '음수재고확인'
    END AS stock_label
FROM DATA_DB.RAW.ERP_STOCK_SNAP
GROUP BY 1, 3
ORDER BY item_cd
LIMIT 10;

-- 실습 3-2: 함수 실행 결과 확인 (테이블 권한 없이 실행 가능)
WITH dummy_data AS (
  SELECT
    NULL::NUMBER          AS amount,
    85                    AS score,
    '2026-03-08'          AS date_text,
    '2026-03-08'::DATE    AS order_date,
    '  snowflake SQL  '   AS raw_text
)
SELECT
  COALESCE(amount, 0)                            AS amount_filled,
  IFF(score >= 80, '합격', '불합격')             AS result,
  TRY_TO_DATE(date_text, 'YYYY-MM-DD')           AS parsed_date,
  TRY_TO_DATE('not-a-date', 'YYYY-MM-DD')        AS invalid_date,
  DATE_TRUNC('MONTH', order_date)                AS month_start,
  DATEADD(DAY, -7, CURRENT_DATE())               AS seven_days_ago,
  UPPER(SUBSTR(TRIM(raw_text), 1, 9))            AS cleaned_text
FROM dummy_data;

-- ---------------------------------------------------------------------
-- 5. JOIN·서브쿼리와 실습 4
-- ---------------------------------------------------------------------
-- 실습 4-1: zone_code로 재고와 채널 정보 합치기
SELECT
    a.item_cd,
    a.item_nm,
    a.zone_code,
    a.zone_stock,
    b.division,
    b.channel
FROM DATA_DB.RAW.ERP_STOCK_SNAP AS a
LEFT JOIN DATA_DB.MAPPING.CHANNEL_ZONE_CODE_MAP AS b
    ON a.zone_code = b.zone_cd
LIMIT 100;

-- 실습 4-2: 최신 스냅샷 날짜 + 매핑
SELECT
    a.item_cd, a.item_nm,
    a.zone_code, a.zone_stock,
    b.division, b.channel
FROM DATA_DB.RAW.ERP_STOCK_SNAP AS a
LEFT JOIN DATA_DB.MAPPING.CHANNEL_ZONE_CODE_MAP AS b
    ON a.zone_code = b.zone_cd
WHERE a.item_cd = 'AA000018'
  AND a.snap_date = (
      SELECT MAX(snap_date)
      FROM DATA_DB.RAW.ERP_STOCK_SNAP
  )
LIMIT 10;

-- ---------------------------------------------------------------------
-- 6. SCM 실무 SQL 예시
-- ---------------------------------------------------------------------
-- 예시 1. 판토스 WMS: 최신 일자 재고
WITH base AS (
    SELECT
        *,
        TRY_TO_DATE(TO_VARCHAR(snap_date)) AS snapshot_dt
    FROM DATA_DB.RAW.PANTOS_STOCK_SNAP
)
SELECT
    CASE
        WHEN "창고코드" = 'KR119298' THEN '여주'
        ELSE '기타/확인필요'
    END AS "창고위치",
    snapshot_dt AS updated_dt,
    "아이템코드",
    "아이템명",
    SUM(COALESCE("재고수량", 0)) AS total_inv,
    SUM(COALESCE("가용수량", 0)) AS avail_inv,
    SUM(COALESCE("예약수량", 0)) AS reserved_inv
FROM base
WHERE snapshot_dt = (SELECT MAX(snapshot_dt) FROM base)
-- 특정 품목만 보려면 아래 조건을 활성화하고 값을 수정하세요.
-- AND "아이템코드" IN ('AA001130', 'AA001579')
GROUP BY ALL;

-- 예시 2. ERP 최신 일자 재고와 저장위치 매핑
WITH stock AS (
    SELECT
        *,
        TRY_TO_DATE(TO_VARCHAR(snap_date)) AS snapshot_dt
    FROM DATA_DB.RAW.ERP_STOCK_SNAP
)
SELECT
    a.zone_code,
    a.zone_name,
    b.division,
    b.channel,
    a.item_cd,
    a.item_nm,
    SUM(COALESCE(a.zone_stock, 0)) AS act_qty
FROM stock AS a
LEFT JOIN DATA_DB.MAPPING.CHANNEL_ZONE_CODE_MAP AS b
    ON a.zone_code = b.zone_cd
WHERE a.snapshot_dt = (SELECT MAX(snapshot_dt) FROM stock)
    AND a.item_cd LIKE '%AK%'
    AND b.division <> '기타'
GROUP BY ALL;

-- 예시 3. 조인 전 중복 키 점검 (결과 0행이면 안전)
SELECT zone_cd, COUNT(*) AS mapping_rows
FROM DATA_DB.MAPPING.CHANNEL_ZONE_CODE_MAP
GROUP BY zone_cd
HAVING COUNT(*) > 1;

SELECT "품목코드", COUNT(*) AS master_rows
FROM DATA_DB.MAPPING.PRODUCT_MASTER
GROUP BY "품목코드"
HAVING COUNT(*) > 1;
