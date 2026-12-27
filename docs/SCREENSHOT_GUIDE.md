# Reading the Athena results

I wanted to know whether one source was contacting many ports on a single
destination. The clearest result was **100 distinct destination ports across
204 rejected flow records** for one address pair.

## What each screenshot shows

| Evidence | What to look for |
| --- | --- |
| [Athena table](images/reviewed/athena-evidence-table-status.png) | The table list marks `vpc_flow_logs` as partitioned. |
| [Query execution](images/reviewed/athena-evidence-query-status.png) | The date-filtered query completed and scanned 7.52 KB. This measures data read by Athena, not traffic volume. |
| [Exploratory SQL](images/reviewed/athena-evidence-port-scan-sql.png) | I filtered for rejected traffic and grouped records by source and destination. Counting distinct ports separates repeated traffic to one port from traffic spread across many ports. |
| [Grouped results](images/reviewed/athena-evidence-scan-counts.png) | Read the two columns together. The row with 100 ports stands out against rows with as few as four. |

## How the threshold changes the result

The exploratory query included pairs with more than three distinct destination
ports. The [saved query](../05_detection_queries.sql) uses more than 15.
A pair with four ports appears in the screenshot but falls below the saved
threshold. The three visible pairs with 100, 21 and 19 ports pass both.

The screenshot calls the second column `total_attempts`. I renamed it
`rejected_flow_records` because `COUNT(*)` counts log rows. A single flow
record can aggregate multiple packets. The saved query also returns the
earliest start and latest end in Unix seconds for each qualifying pair.

## What I would check next

The query groups a full day of traffic. I would narrow the time window to see
whether the contacts arrived in a burst or accumulated throughout the day,
then check the source's role before deciding how to respond.
