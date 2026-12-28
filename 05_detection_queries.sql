-- Detection queries for the VPC flow log lab.
-- Set the partition filters to the investigation period before running each query.

-- ============================================================
-- 1. PORT SCAN DETECTION
-- Address pairs with rejected flows to more than 15 distinct ports in one day.
-- ============================================================
SELECT
  srcaddr,
  dstaddr,
  COUNT(DISTINCT dstport) AS distinct_ports_hit,
  COUNT(*) AS rejected_flow_records,
  MIN(start) AS window_start,
  MAX("end") AS window_end
FROM vpc_flow_logs
WHERE year = '2026' AND month = '08' AND day = '13'
  AND action = 'REJECT'
GROUP BY srcaddr, dstaddr
HAVING COUNT(DISTINCT dstport) > 15
ORDER BY distinct_ports_hit DESC;


-- ============================================================
-- 2. REJECTED TRAFFIC OVER TIME
-- Compare hourly counts across the selected month.
-- ============================================================
SELECT
  year, month, day, hour,
  COUNT(*) AS rejected_flows,
  COUNT(DISTINCT srcaddr) AS distinct_sources
FROM vpc_flow_logs
WHERE year = '2026' AND month = '08'
  AND action = 'REJECT'
GROUP BY year, month, day, hour
ORDER BY year, month, day, hour;


-- ============================================================
-- 3. TOP TALKERS BY BYTES
-- Accepted egress includes internal and external destinations.
-- ============================================================
SELECT
  srcaddr,
  dstaddr,
  dstport,
  SUM(bytes) AS total_bytes,
  COUNT(*) AS flow_count
FROM vpc_flow_logs
WHERE year = '2026' AND month = '08' AND day = '13'
  AND action = 'ACCEPT'
  AND flow_direction = 'egress'
GROUP BY srcaddr, dstaddr, dstport
ORDER BY total_bytes DESC
LIMIT 25;


-- ============================================================
-- 4. REPEATED SSH TRAFFIC
-- Review daily TCP port 22 counts alongside host authentication logs.
-- ============================================================
SELECT
  srcaddr,
  dstaddr,
  COUNT(*) AS flow_records,
  SUM(CASE WHEN action = 'REJECT' THEN 1 ELSE 0 END) AS rejected,
  SUM(CASE WHEN action = 'ACCEPT' THEN 1 ELSE 0 END) AS accepted
FROM vpc_flow_logs
WHERE year = '2026' AND month = '08' AND day = '13'
  AND protocol = 6 AND dstport = 22
GROUP BY srcaddr, dstaddr
HAVING COUNT(*) > 10
ORDER BY flow_records DESC;


-- ============================================================
-- 5. BEACONING CANDIDATES
-- Compare intervals between accepted flows for each address pair and port.
-- A regular pattern can also come from routine monitoring.
-- Add flow_direction/aggregation filters and adjust LIMIT on busy VPCs.
-- ============================================================
SELECT
  srcaddr, dstaddr, dstport,
  start AS start_time,
  start - LAG(start) OVER (
    PARTITION BY srcaddr, dstaddr, dstport ORDER BY start
  ) AS seconds_since_last_flow
FROM vpc_flow_logs
WHERE year = '2026' AND month = '08' AND day = '13'
  AND action = 'ACCEPT'
ORDER BY srcaddr, dstaddr, dstport, start
LIMIT 100;


-- ============================================================
-- 6. PROTOCOL / TRAFFIC MIX SUMMARY
-- Summarize one day of protocol and action totals.
-- ============================================================
SELECT
  protocol,
  action,
  COUNT(*) AS flow_count,
  SUM(bytes) AS total_bytes
FROM vpc_flow_logs
WHERE year = '2026' AND month = '08' AND day = '13'
GROUP BY protocol, action
ORDER BY total_bytes DESC;
