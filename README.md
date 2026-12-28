# VPC Flow Logs and Athena Threat Hunting Lab

I built this lab to practice investigating VPC Flow Logs with Athena. I used a
small EC2 instance to generate network telemetry, stored the logs in S3, and
queried the data with Athena to look for scanning, denied traffic, and unusual
connection patterns.

## What I Built

```text
EC2 instance in a VPC
        |
        v
VPC Flow Logs (ALL traffic, Parquet, hourly Hive partitions)
        |
        v
Amazon S3
        |
        v
Amazon Athena external table with partition projection
        |
        v
SQL investigation queries
```

I captured both `ACCEPT` and `REJECT` records. The queries use flow direction
to isolate egress and byte counts to rank transfers. I also collected TCP flags
and packet counts for follow-up analysis.

## What I looked for

| Query | What I checked |
| --- | --- |
| 1. Port scans | Address pairs with rejected flows to more than 15 distinct destination ports in one day. |
| 2. Rejected traffic | Rejected flows and distinct sources per hour across one month. |
| 3. Top talkers | The 25 busiest accepted egress groups by bytes, grouped by source, destination and port. |
| 4. SSH activity | Address pairs with more than 10 TCP port 22 records in one day, with separate accepted and rejected counts. |
| 5. Beaconing candidates | Seconds between accepted flows for each source, destination and port. |
| 6. Traffic mix | Daily flow and byte totals by protocol and action. |

## What stood out in the flow logs

I grouped rejected traffic by source and destination for one day. In my
controlled scan, one pair accounted for **204 rejected flow records across
100 distinct destination ports**. The number of different ports drew my
attention because repeated traffic to one service can also produce many rows.

![Distinct destination ports and rejected flow records by address pair](docs/images/reviewed/athena-evidence-scan-counts.png)

I used a threshold of more than three ports for the results above.
The saved query uses more than 15. The [Athena results guide](docs/SCREENSHOT_GUIDE.md)
walks through the table, query execution and SQL, including why I renamed
`total_attempts` to `rejected_flow_records`.

An `ACCEPT` record shows that the network allowed the traffic. I would need
host authentication logs to confirm a successful SSH login.

## Try the queries locally

Run `python 03_replay.py` (or `python3 03_replay.py`) with Python 3.9 or later. The script loads 28 synthetic
records into an in-memory SQLite table and executes all six saved queries.
It needs only the Python standard library and validates SQLite-compatible query logic rather than Athena partition projection or Parquet types.

The first query should return 16 rejected records across 16 ports. The fourth
should show 11 accepted TCP port 22 records. The fifth shows 60-second gaps
between those records. The screenshots above come from my Athena investigation.
The local replay checks the query logic on a separate sample.

## Query existing flow logs in Athena

1. Use a dataset with the custom fields from [02_enable_flow_logs.sh](02_enable_flow_logs.sh)
   and hourly Hive-compatible Parquet partitions. Configure a private Athena
   query results location outside the log prefix.
2. In [04_create_athena_table.sql](04_create_athena_table.sql), replace
   `BUCKET_NAME`, `ACCOUNT_ID` and `REGION`. Leave the partition variables
   such as `${aws-account-id}` intact. Adjust the projected year range to
   include your data.
3. Run the single DDL statement in Athena. For an existing table, compare its
   schema and projection settings first. Afterward, uncomment and run the sample
   `SELECT` separately with a date that has files in S3.
4. Set the partition filters in [05_detection_queries.sql](05_detection_queries.sql)
   and run one query at a time. Query 2 covers a month. The others cover
   one day.

## Optional AWS lab setup

The Bash scripts create billable resources in a dedicated lab account.
Use Python 3 (`python3`) and AWS CLI v2 with permissions for EC2, VPC Flow Logs and S3. Run the
scripts from the repository root in a private working directory.

1. Set the region and network ranges in `00_config.sh`. Export `MY_IP`
   as your public IPv4 address with a `/32` suffix.
2. Run `bash 01_setup_vpc.sh` to create the network and EC2 instance.
   The security group allows inbound SSH from that single address.
   Keep the generated key and `.lab_state` private.
3. Run `bash 02_enable_flow_logs.sh` to create the encrypted log bucket and
   enable flow logs. Check delivery status and wait for Parquet files in S3.
   The bucket policy scopes writes and ACL checks to the account and region.
4. Follow the Athena steps above. If setup stops partway through, inspect
   the saved resource IDs and the account for partially created resources.
5. Run `bash 06_cleanup.sh` with the same account, region and state file to
   remove the lab network, instance, key pair and flow log. Review the S3
   bucket, query results and Athena table separately for retention and costs.
   Cleanup uses the key ID saved during creation. Older state files without an
   ID leave the remote key and PEM untouched. Cleanup removes the local PEM
   only when its contents match the SHA-256 digest saved during setup.
   If cleanup fails, check which
   resources remain before retrying because earlier deletions may have succeeded.

[AWS flow log delivery permissions](https://docs.aws.amazon.com/vpc/latest/userguide/flow-logs-s3-permissions.html)
and [Athena Parquet table reference](https://docs.aws.amazon.com/athena/latest/ug/vpc-flow-logs-parquet.html)
