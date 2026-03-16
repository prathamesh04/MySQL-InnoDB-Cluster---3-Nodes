# 🌍 Aurora Global Cluster, Write Forwarding & MySQL Shell — Deep Dive Guide

**Author:** Prathamesh Hukkeri | Database Engineer  
**Purpose:** Client Review — DB Migration Project  
**Date:** March 2026  

---

## 📑 Table of Contents

1. [What is Amazon Aurora?](#1-what-is-amazon-aurora)
2. [How Aurora Works Internally](#2-how-aurora-works-internally)
3. [Aurora Global Cluster](#3-aurora-global-cluster)
4. [Write Forwarding](#4-write-forwarding)
5. [MySQL Shell — Backup, Restore & Dumper](#5-mysql-shell--backup-restore--dumper)
6. [Migration Path: MySQL InnoDB Cluster → Aurora](#6-migration-path-mysql-innodb-cluster--aurora)

---

## 1. What is Amazon Aurora?

**Amazon Aurora** is a fully managed, cloud-native relational database engine built by AWS. It is **MySQL and PostgreSQL compatible**, meaning your existing MySQL 8.0 applications, drivers, and queries work without modification.

> Think of Aurora as MySQL — but re-engineered from the ground up to exploit distributed cloud storage, delivering up to **5× the throughput** of standard MySQL on the same hardware.

### Key Characteristics

| Property | Aurora | Standard MySQL |
|---|---|---|
| Storage | Distributed, auto-grows up to 128 TiB | Attached EBS volume, manual sizing |
| Replication | Storage-level (no binlog copying between replicas) | Binlog-based (I/O thread, SQL thread) |
| Replicas | Up to 15 Aurora Replicas, ~10–20 ms lag | Limited replicas, higher lag |
| Failover | < 30 seconds (typically < 10 s) | Minutes (manual or MHA/Orchestrator) |
| Backups | Continuous to S3, no I/O impact | Snapshot-based, causes I/O freeze |
| High Availability | Automatic, Multi-AZ by default | Requires manual InnoDB Cluster setup |
| Endpoint | Writer + Reader endpoints abstracted | App must handle failover logic |

### Compatibility with Your Project

Your current stack — **MySQL 8.0.41 InnoDB Cluster** — migrates to Aurora MySQL 3.x (MySQL 8.0 compatible) with:
- Same SQL syntax
- Same `mysql` client tools
- Same `my.cnf`-style parameters (most are supported)
- Direct use of MySQL Shell dump/load

---

## 2. How Aurora Works Internally

Understanding Aurora's internal architecture is critical to explaining why it behaves differently from standard MySQL.

### 2.1 Decoupled Compute and Storage

```
┌──────────────────────────────────────────────────────────────────────┐
│                         AURORA ARCHITECTURE                          │
│                                                                      │
│   ┌─────────────────────────────────────────────────────────────┐    │
│   │                  COMPUTE LAYER (EC2-like)                   │    │
│   │                                                              │    │
│   │   ┌──────────────────┐      ┌──────────────────────────┐    │    │
│   │   │  Writer Instance  │      │  Reader Instance(s) x15  │    │    │
│   │   │  (Primary DB)     │      │  (Aurora Replicas)       │    │    │
│   │   │  Handles all DML  │      │  Read-only, <20ms lag    │    │    │
│   │   └────────┬─────────┘      └───────────┬──────────────┘    │    │
│   └────────────│──────────────────────────────│──────────────────┘    │
│                │                              │                       │
│                ▼ Writes (redo log only)        ▼ Reads                │
│   ┌──────────────────────────────────────────────────────────────┐   │
│   │                   AURORA CLUSTER VOLUME                       │   │
│   │          (Distributed, Self-healing Storage Layer)            │   │
│   │                                                               │   │
│   │  ┌────────┐  ┌────────┐  ┌────────┐  ┌────────┐  ┌────────┐  │   │
│   │  │  AZ-1  │  │  AZ-1  │  │  AZ-2  │  │  AZ-2  │  │  AZ-3  │  │   │
│   │  │  Copy1 │  │  Copy2 │  │  Copy3 │  │  Copy4 │  │  Copy5 │  │   │
│   │  └────────┘  └────────┘  └────────┘  └────────┘  └────────┘  │   │
│   │              6 COPIES across 3 AZs (2 per AZ)                │   │
│   └──────────────────────────────────────────────────────────────┘   │
└──────────────────────────────────────────────────────────────────────┘
```

### 2.2 The Aurora Cluster Volume

- Aurora maintains **6 copies** of your data across **3 Availability Zones** (2 per AZ).
- Uses a **quorum-based write** model: a write is committed when **4 out of 6** copies confirm it.
- A read only needs **3 out of 6** copies to agree.
- This means Aurora can **tolerate**:
  - The loss of an **entire AZ** + 1 extra node — and still serve writes.
  - The loss of 2 nodes across AZs — and still serve reads.

### 2.3 How Writes Work (No Binlog Shipping to Replicas!)

In standard MySQL InnoDB Cluster:
```
Writer → binlog → I/O Thread → Relay Log → SQL Thread → Replica
```
This is **asynchronous** and **CPU/network intensive**.

In Aurora:
```
Writer → sends only REDO LOG records → Cluster Volume (6 copies)
Reader → reads DIRECTLY from the same Cluster Volume (shared storage)
```

Key insight: **Aurora Replicas do not receive or re-execute SQL.** They simply read from the same storage the writer writes to. This eliminates replica lag almost entirely (typically 10–20 ms).

### 2.4 Automatic Failover

1. Aurora continuously monitors the writer instance via a heartbeat.
2. On failure, Aurora promotes the **least-lagging reader** as the new writer.
3. The **Writer Endpoint DNS** is updated within **30 seconds** (usually < 10 s).
4. Your application reconnects to the same endpoint — no config change needed.

### 2.5 Continuous Backup to S3

- Aurora **streams redo logs to S3 continuously** (every 5 minutes for older versions; near-real-time in Aurora v3).
- This enables **Point-in-Time Recovery (PITR)** to any second within the retention window (1–35 days).
- No I/O penalty on the database — unlike `mysqldump` or snapshots on standard MySQL.

---

## 3. Aurora Global Cluster

### 3.1 What is an Aurora Global Cluster?

An **Aurora Global Cluster** extends a single Aurora database across **multiple AWS regions**. It has:
- **One Primary Region** — handles all reads and writes.
- **Up to 5 Secondary Regions** — receive replicated data and serve read-only traffic.

```
┌──────────────────────────────────────────────────────────────────────────┐
│                       AURORA GLOBAL CLUSTER                              │
│                                                                          │
│   ┌─────────────────────────────────┐                                    │
│   │       PRIMARY REGION            │                                    │
│   │       (e.g., ap-south-1 Mumbai) │                                    │
│   │                                 │                                    │
│   │   Writer Instance  ──┐          │                                    │
│   │   Reader Instance(s) │          │                                    │
│   │   Aurora Cluster Vol.│          │                                    │
│   └──────────────────────│──────────┘                                    │
│                           │  Dedicated Replication Infrastructure        │
│                           │  (Storage-level replication, NOT binlog)     │
│                           │  Latency: < 1 second (typically 100–200 ms)  │
│                           │                                              │
│        ┌──────────────────▼─────────────────────────────┐               │
│        │       SECONDARY REGION 1                        │               │
│        │       (e.g., us-east-1 Virginia)                │               │
│        │                                                 │               │
│        │   Readers (Read-Only by default)                │               │
│        │   Can be promoted to Writer in DR               │               │
│        └─────────────────────────────────────────────────┘               │
│                                                                          │
│        ┌─────────────────────────────────────────────────┐               │
│        │       SECONDARY REGION 2 (optional)             │               │
│        │       (e.g., eu-west-1 Ireland)                 │               │
│        └─────────────────────────────────────────────────┘               │
└──────────────────────────────────────────────────────────────────────────┘
```

### 3.2 How the Replication Works

- Replication is **storage-level**, not binlog-based.
- The primary region's storage nodes send **redo log records** directly to secondary region storage nodes.
- This happens over a **dedicated, high-throughput AWS backbone** (not the public internet).
- Typical **replication lag < 1 second** (measured RPO in practice: ~100–200 ms).

### 3.3 RPO and RTO

| Metric | Value |
|---|---|
| **RPO** (Recovery Point Objective) | Typically < 1 second |
| **RTO** (Recovery Time Objective — planned failover) | 60–120 seconds |
| **RTO** (Recovery Time Objective — unplanned failover) | < 1 minute (with Global Database Detach) |

### 3.4 Use Cases for Aurora Global Cluster

| Use Case | Why Aurora Global Cluster? |
|---|---|
| **Disaster Recovery (DR)** | Promote secondary region to writer in < 1 min if primary region goes down |
| **Low-latency Global Reads** | Users in Europe read from `eu-west-1` instead of routing to `ap-south-1` |
| **Data Residency / Compliance** | Keep a copy of data in a specific region for regulatory requirements |
| **Business Continuity** | Multi-region active-passive setup with sub-second lag |
| **Zero-downtime Region Migration** | Promote secondary, re-point application, demote old primary |

### 3.5 Planned vs. Unplanned Failover

#### Planned Failover (Switchover)
Used for maintenance, region migration, or zero-downtime upgrades.

```
1. Pause writes on primary (application-level or use managed switchover)
2. Wait for secondary lag to reach 0
3. Promote secondary to primary (< 60 seconds)
4. Update application connection string to new writer endpoint
5. Old primary becomes a secondary
```

#### Unplanned Failover (Detach and Promote)
Used when the primary region is completely unavailable.

```
1. Detect primary region failure
2. In RDS console or CLI: select secondary cluster → "Remove from Global Cluster" (Detach)
3. The secondary becomes a standalone Aurora cluster (writeable)
4. Re-point application to the new writer endpoint
5. After primary region recovers: re-add it as a new secondary
```

### 3.6 Global Cluster vs. Multi-AZ vs. Read Replica

| Feature | Multi-AZ | Aurora Replica | Aurora Global Cluster |
|---|---|---|---|
| Scope | Single Region | Single Region | Multi-Region |
| Purpose | HA Failover | Read Scaling | DR + Global Reads |
| Replication Lag | ~0 ms (synchronous) | ~10–20 ms | ~100–200 ms |
| Failover Time | < 30 s | < 30 s | < 60 s (planned), < 1 min (unplanned) |
| Data Copies | 6 within region | Shared with writer | 6 per region |

---

## 4. Write Forwarding

### 4.1 What is Write Forwarding?

By default, secondary regions in an Aurora Global Cluster are **read-only**. Any write attempt to a secondary region returns an error:

```sql
ERROR 1290 (HY000): The MySQL server is running with the --read-only option
```

**Write Forwarding** (also called **Global Write Forwarding**) is a feature that allows applications connected to a **secondary region** to issue **DML writes** (INSERT, UPDATE, DELETE) — and Aurora automatically **forwards those writes to the primary region** for execution.

> From the application's perspective: it connects to the secondary region and writes as normal. Aurora handles the forwarding transparently.

### 4.2 Architecture of Write Forwarding

```
┌────────────────────────────────────────────────────────────────────────────┐
│                         WRITE FORWARDING FLOW                              │
│                                                                            │
│   APPLICATION (in Secondary Region / e.g., EU users)                      │
│        │                                                                   │
│        │  SQL: INSERT INTO orders VALUES (...)                             │
│        ▼                                                                   │
│   ┌──────────────────────────────────┐                                     │
│   │  SECONDARY REGION WRITER INSTANCE │                                     │
│   │  (Aurora detects this is a write) │                                     │
│   └──────────────┬───────────────────┘                                     │
│                  │  Forwards write over AWS backbone                        │
│                  │  (adds ~latency = RTT to primary region)                 │
│                  ▼                                                          │
│   ┌──────────────────────────────────┐                                     │
│   │  PRIMARY REGION WRITER INSTANCE  │                                     │
│   │  Executes the write              │                                     │
│   │  Commits to Cluster Volume       │                                     │
│   └──────────────┬───────────────────┘                                     │
│                  │  Replicates back to Secondary via storage replication    │
│                  ▼                                                          │
│   ┌──────────────────────────────────┐                                     │
│   │  SECONDARY REGION STORAGE        │                                     │
│   │  Data is now visible to readers  │                                     │
│   └──────────────────────────────────┘                                     │
└────────────────────────────────────────────────────────────────────────────┘
```

### 4.3 How to Enable Write Forwarding

**Step 1 — Enable on the Global Cluster:**
```bash
aws rds modify-global-cluster \
  --global-cluster-identifier my-global-cluster \
  --enable-global-write-forwarding
```

**Step 2 — Enable on the Secondary Cluster:**
```bash
aws rds modify-db-cluster \
  --db-cluster-identifier my-secondary-cluster \
  --enable-global-write-forwarding
```

**Step 3 — Connect with the `enable_local_write_forwarding` session variable:**
```sql
-- On the secondary region connection:
SET @@SESSION.aurora_replica_read_consistency = 'EVENTUAL';
-- Writes are now automatically forwarded to primary
INSERT INTO my_table VALUES (...);
```

Or configure it at the parameter group level:
```ini
aurora_fwd_writer_idle_timeout  = 60
aurora_fwd_writer_max_connections_pct = 10
```

### 4.4 Important Limitations of Write Forwarding

| Limitation | Detail |
|---|---|
| **Latency** | Every write adds the round-trip latency to the primary region (e.g., EU → Mumbai = ~150 ms) |
| **No DDL** | `CREATE TABLE`, `ALTER TABLE`, `DROP TABLE` cannot be forwarded — must connect to primary |
| **No multi-statement transactions** | Forwarding works best with simple, single-statement writes |
| **No XA transactions** | Not supported with write forwarding |
| **Read-your-writes consistency** | After a forwarded write, reads on the secondary may not immediately see the data (eventual consistency). Use `aurora_replica_read_consistency = SESSION` for read-your-writes guarantee |
| **Connection limits** | Forwarded connections count against the primary's `max_connections` |

### 4.5 Read Consistency Options

When using write forwarding, you can tune read consistency:

```sql
-- EVENTUAL: Reads may be slightly behind (default, lowest latency)
SET @@SESSION.aurora_replica_read_consistency = 'EVENTUAL';

-- SESSION: After a write, subsequent reads in the same session see the write
SET @@SESSION.aurora_replica_read_consistency = 'SESSION';

-- GLOBAL: All reads in the session use global read consistency (highest latency)
SET @@SESSION.aurora_replica_read_consistency = 'GLOBAL';
```

### 4.6 When to Use Write Forwarding vs. Direct Primary Connection

| Scenario | Recommendation |
|---|---|
| Simple, low-frequency writes from a secondary region | ✅ Write Forwarding |
| Heavy OLTP workload from a secondary region | ❌ Connect directly to primary |
| Read-heavy workload with occasional writes | ✅ Write Forwarding |
| DDL changes (ALTER TABLE, schema migration) | ❌ Connect directly to primary |
| Reporting with rare data corrections | ✅ Write Forwarding |

---

## 5. MySQL Shell — Backup, Restore & Dumper

**MySQL Shell** (`mysqlsh`) is the modern, recommended tool for MySQL backup and restore. It replaces `mysqldump` for large-scale migrations and offers significant advantages:

| Feature | `mysqldump` | MySQL Shell Dump |
|---|---|---|
| Parallel execution | ❌ Single-threaded | ✅ Multi-threaded (configurable) |
| Chunk-based dump | ❌ Full table at once | ✅ Splits large tables into chunks |
| S3 / OCI export | ❌ Local only | ✅ Direct to S3/OCI bucket |
| Progress tracking | ❌ | ✅ Real-time progress |
| Compression | Basic (`--compress`) | ✅ zstd / gzip |
| Incremental load | ❌ | ✅ Resume on failure |
| Compatible with Aurora | Limited | ✅ Full Aurora/RDS support |

### 5.1 MySQL Shell Installation

```bash
# Ubuntu 22.04 (same OS as your cluster nodes)
wget https://dev.mysql.com/get/mysql-apt-config_0.8.29-1_all.deb
sudo dpkg -i mysql-apt-config_0.8.29-1_all.deb
sudo apt-get update
sudo apt-get install -y mysql-shell

# Verify
mysqlsh --version
```

### 5.2 Connecting to MySQL via MySQL Shell

```bash
# Connect to your InnoDB Cluster primary node
mysqlsh mysql://admin@10.0.1.122:3306

# Or connect to Aurora
mysqlsh mysql://admin@<aurora-writer-endpoint>:3306

# JavaScript mode (default) or SQL mode
\sql   # switch to SQL mode
\js    # switch to JavaScript mode
\py    # switch to Python mode
```

### 5.3 Dump Instance (Full Server Backup)

`util.dumpInstance()` dumps **all schemas** (excluding system schemas) from a MySQL server.

#### Basic Usage

```javascript
// Connect to MySQL Shell
mysqlsh mysql://root@10.0.1.122:3306

// In MySQL Shell (JS mode):
util.dumpInstance("/backup/full_dump", {
  threads: 4,
  consistent: true,
  compression: "zstd"
})
```

#### Key Options

| Option | Description | Default |
|---|---|---|
| `threads` | Number of parallel dump threads | 4 |
| `consistent` | Lock-free consistent dump (uses FTWRL) | `true` |
| `compression` | `"zstd"` / `"gzip"` / `"none"` | `"zstd"` |
| `excludeSchemas` | Skip specific schemas | `[]` |
| `includeSchemas` | Dump only listed schemas | all |
| `dryRun` | Validate without writing | `false` |
| `maxRate` | Throttle network bandwidth | unlimited |
| `bytesPerChunk` | Target chunk size (e.g., `"64M"`) | `"64M"` |

#### Dump to Amazon S3

```javascript
util.dumpInstance("s3://my-migration-bucket/full-dump/", {
  s3BucketName: "my-migration-bucket",
  s3Region: "ap-south-1",
  threads: 8,
  compression: "zstd"
})
```

### 5.4 Dump Schemas (Specific Databases)

```javascript
// Dump specific schemas
util.dumpSchemas(
  ["prathamesh_hukkeri_db", "app_db"],
  "/backup/schema_dump",
  {
    threads: 4,
    compression: "zstd"
  }
)
```

### 5.5 Dump Tables (Specific Tables)

```javascript
// Dump specific tables
util.dumpTables(
  "prathamesh_hukkeri_db",
  ["replication_proof", "users", "orders"],
  "/backup/tables_dump",
  {
    threads: 4
  }
)
```

### 5.6 Load Dump (Restore)

`util.loadDump()` loads a dump created by `dumpInstance`, `dumpSchemas`, or `dumpTables`.

#### Basic Restore

```javascript
// Connect to target (e.g., Aurora)
mysqlsh mysql://admin@<aurora-endpoint>:3306

// Restore
util.loadDump("/backup/full_dump", {
  threads: 8,
  progressFile: "/tmp/load_progress.json",
  resetProgress: false
})
```

#### Restore from S3 to Aurora

```javascript
util.loadDump("s3://my-migration-bucket/full-dump/", {
  s3BucketName: "my-migration-bucket",
  s3Region: "ap-south-1",
  threads: 8,
  ignoreVersion: true,           // skip version compatibility check
  skipBinlog: true,              // skip writing to binlog on target (faster)
  progressFile: "/tmp/load_progress.json"
})
```

#### Key Load Options

| Option | Description |
|---|---|
| `threads` | Parallel load threads (match your Aurora instance vCPUs) |
| `progressFile` | Track progress — allows resuming after failure |
| `resetProgress` | Set `true` to restart from scratch |
| `skipBinlog` | Skip writing to binlog on target (recommended for initial load) |
| `ignoreVersion` | Ignore source/target version mismatch warnings |
| `excludeSchemas` | Skip specific schemas during load |
| `includeSchemas` | Load only specific schemas |
| `deferTableIndexes` | Load data first, create indexes after (faster for large tables) |
| `analyzeTables` | Run ANALYZE TABLE after load |
| `updateGtidSet` | Update GTID set after load (`"append"` / `"replace"` / `"off"`) |

### 5.7 The MySQL Shell Dumper — How It Works Internally

The **Dumper** is the engine behind `util.dumpInstance()` / `util.dumpSchemas()` / `util.dumpTables()`. Understanding it helps you tune performance.

#### Parallel Chunking

```
┌──────────────────────────────────────────────────────────┐
│                  MYSQL SHELL DUMPER ENGINE                │
│                                                          │
│   Schema Discovery → Metadata Dump (DDL files)           │
│        │                                                  │
│        ▼                                                  │
│   For each table:                                         │
│   ┌──────────────────────────────────────────────────┐   │
│   │  Determine chunk boundaries (by PK or row count) │   │
│   │  Split table into N chunks of ~64 MB each        │   │
│   └──────────────┬───────────────────────────────────┘   │
│                  │                                        │
│   ┌──────────────▼───────────────────────────────────┐   │
│   │  Thread Pool (configurable, default: 4 threads)   │   │
│   │                                                   │   │
│   │  Thread 1: Dump chunk 1 → file_1.tsv.zst         │   │
│   │  Thread 2: Dump chunk 2 → file_2.tsv.zst         │   │
│   │  Thread 3: Dump chunk 3 → file_3.tsv.zst         │   │
│   │  Thread 4: Dump chunk 4 → file_4.tsv.zst         │   │
│   └───────────────────────────────────────────────────┘   │
└──────────────────────────────────────────────────────────┘
```

#### Output File Structure

```
/backup/full_dump/
├── @.json                      # Dump metadata (version, timestamp, options)
├── @.sql                       # Global SQL (GTID, character sets)
├── prathamesh_hukkeri_db.json  # Schema metadata
├── prathamesh_hukkeri_db.sql   # CREATE SCHEMA statement
├── prathamesh_hukkeri_db@replication_proof.json  # Table metadata
├── prathamesh_hukkeri_db@replication_proof.sql   # CREATE TABLE DDL
├── prathamesh_hukkeri_db@replication_proof@@0.tsv.zst  # Chunk 0 data
├── prathamesh_hukkeri_db@replication_proof@@1.tsv.zst  # Chunk 1 data
└── ...
```

### 5.8 Monitoring Dump and Load Progress

```javascript
// Progress is printed to console in real time:
// [Worker000] prathamesh_hukkeri_db@replication_proof@@0: Records: 1000000, Bytes: 45.2 MB, 95.3 MB/s

// Check dump status file
util.dumpInstance("/backup/full_dump", {
  showProgress: true,
  progressFile: "/tmp/dump_progress.json"
})
```

### 5.9 Complete Migration Workflow: InnoDB Cluster → Aurora

```bash
# ─────────────────────────────────────────────────────────
# STEP 1: On SOURCE (MySQL InnoDB Primary — 10.0.1.122)
# ─────────────────────────────────────────────────────────

mysqlsh mysql://root@10.0.1.122:3306

# In MySQL Shell:
util.dumpInstance("s3://my-migration-bucket/innodb-to-aurora/", {
  s3BucketName:  "my-migration-bucket",
  s3Region:      "ap-south-1",
  threads:       4,
  consistent:    true,
  compression:   "zstd",
  excludeSchemas: ["sys", "mysql", "information_schema", "performance_schema"]
})

# ─────────────────────────────────────────────────────────
# STEP 2: On TARGET (Aurora MySQL Writer Endpoint)
# ─────────────────────────────────────────────────────────

mysqlsh mysql://admin@<aurora-writer-endpoint>:3306

# In MySQL Shell:
util.loadDump("s3://my-migration-bucket/innodb-to-aurora/", {
  s3BucketName:       "my-migration-bucket",
  s3Region:           "ap-south-1",
  threads:            8,
  skipBinlog:         true,
  ignoreVersion:      true,
  deferTableIndexes:  "fulltext",
  analyzeTables:      "on",
  progressFile:       "/tmp/aurora_load_progress.json"
})

# ─────────────────────────────────────────────────────────
# STEP 3: Verify on Aurora
# ─────────────────────────────────────────────────────────

\sql
SELECT table_schema, table_name, table_rows
FROM information_schema.tables
WHERE table_schema NOT IN ('sys','mysql','information_schema','performance_schema')
ORDER BY table_schema, table_name;
```

---

## 6. Migration Path: MySQL InnoDB Cluster → Aurora

This section ties together the entire guide in the context of this project.

### 6.1 Why Migrate from InnoDB Cluster to Aurora?

| Consideration | MySQL InnoDB Cluster | Aurora MySQL |
|---|---|---|
| Management overhead | High (manual failover tuning, binlog management) | Low (fully managed) |
| Multi-region DR | Complex (requires custom setup) | Built-in Global Cluster |
| Backup | Manual (MySQL Shell dump or `mysqldump`) | Automatic continuous backup to S3 |
| Read scaling | Limited replicas | Up to 15 read replicas |
| Cost | EC2 + EBS + your ops time | RDS pricing (slightly higher, but ops savings) |
| Storage management | Manual EBS sizing | Auto-grows to 128 TiB |

### 6.2 High-Level Migration Architecture

```
CURRENT STATE                              TARGET STATE
──────────────                             ────────────
MySQL InnoDB Cluster (3 nodes)   ──►   Aurora Global Cluster
  Primary:    10.0.1.122                   Primary Region: ap-south-1
  Secondary:  10.0.1.180                   Secondary Region: us-east-1 (DR)
  Secondary:  10.0.1.235
  Region: ap-south-1 (Mumbai)
  
  Migration Tool: MySQL Shell dumpInstance → loadDump
```

### 6.3 Key Questions a Client May Ask

**Q: How long will the migration take?**  
A: Depends on data size. MySQL Shell with 8 threads typically achieves 200–500 MB/s on a fast network. A 100 GB database loads in ~3–8 minutes on a `db.r6g.2xlarge` Aurora instance.

**Q: Will there be downtime?**  
A: Minimal. Use MySQL Shell dump with `consistent: true`, then use **binlog-based CDC** (AWS DMS or native replication) to sync changes during cutover. Final cutover window is typically < 1 minute.

**Q: Is Aurora really MySQL compatible?**  
A: Yes, Aurora MySQL 3.x is based on MySQL 8.0. All your queries, stored procedures, and `my.cnf` settings (with minor exceptions) work as-is.

**Q: What happens if the primary region (Mumbai) goes down completely?**  
A: With Aurora Global Cluster, promote the secondary region (e.g., Virginia) to primary in < 1 minute. Your application reconnects to the new writer endpoint. RPO is < 1 second.

**Q: Can our European office write directly to their local database?**  
A: Yes — enable **Write Forwarding** on the European secondary region. Writes are transparently forwarded to Mumbai (primary), replicated back to Europe in < 1 second. For DDL or heavy writes, connect to the primary directly.

---

## 📚 Reference

| Resource | Link |
|---|---|
| Aurora MySQL Documentation | https://docs.aws.amazon.com/AmazonRDS/latest/AuroraUserGuide/ |
| Aurora Global Database | https://docs.aws.amazon.com/AmazonRDS/latest/AuroraUserGuide/aurora-global-database.html |
| Write Forwarding | https://docs.aws.amazon.com/AmazonRDS/latest/AuroraUserGuide/aurora-global-database-write-forwarding.html |
| MySQL Shell Dump & Load | https://dev.mysql.com/doc/mysql-shell/8.0/en/mysql-shell-utilities-dump-instance-schema.html |
| MySQL Shell Install | https://dev.mysql.com/doc/mysql-shell/8.0/en/mysql-shell-install.html |

---

*Prepared by Prathamesh Hukkeri — Database Engineer | March 2026*
