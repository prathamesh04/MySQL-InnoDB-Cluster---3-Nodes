# 🗄️ MySQL InnoDB Cluster - 3 Node Group Replication on AWS

**Author:** Prathamesh Hukkeri | Database Engineer  
**Date:** February 7, 2026  
**Status:** ✅ Production-Ready Cluster Deployed

---

## 📋 Project Overview

Designed, provisioned, and automated a **3-node MySQL InnoDB Cluster** using **Group Replication** on AWS, fully automated with **Terraform** (Infrastructure) and **Ansible** (Configuration Management).

This project demonstrates end-to-end database infrastructure engineering — from cloud provisioning to cluster-level replication and automatic failover.

---

## 🏗️ Architecture

```
                    ┌─────────────────────────────────────────────┐
                    │              AWS VPC (10.0.0.0/16)          │
                    │           Region: ap-south-1 (Mumbai)       │
                    │                                             │
                    │   ┌─────────────────────────────────────┐   │
                    │   │      Subnet: 10.0.1.0/24            │   │
                    │   │                                     │   │
                    │   │  ┌───────────┐  ┌───────────────┐   │   │
                    │   │  │ Node-1    │  │ Group         │   │   │
                    │   │  │ PRIMARY   │◄─┤ Replication   │   │   │
                    │   │  │10.0.1.122 │  │ Port: 33061   │   │   │
                    │   │  │ :3306     │  └───────┬───────┘   │   │
                    │   │  └─────┬─────┘          │           │   │
                    │   │        │                 │           │   │
                    │   │   ┌────▼────┐      ┌────▼────┐      │   │
                    │   │   │ Node-2  │      │ Node-3  │      │   │
                    │   │   │SECONDARY│      │SECONDARY│      │   │
                    │   │   │10.0.1.180│     │10.0.1.235│     │   │
                    │   │   │ :3306   │      │ :3306   │      │   │
                    │   │   └─────────┘      └─────────┘      │   │
                    │   └─────────────────────────────────────┘   │
                    └─────────────────────────────────────────────┘
```

---

## 🖥️ Cluster Details

| Component       | Details                                    |
|----------------|--------------------------------------------|
| **Database**    | MySQL 8.0.41 Community Server              |
| **Cluster Type**| InnoDB Cluster (Group Replication)         |
| **Topology**    | Single-Primary (Auto-failover enabled)     |
| **Nodes**       | 3 (1 Primary + 2 Secondary)               |
| **Cloud**       | AWS EC2                                    |
| **Instance**    | t3.micro (1 vCPU, 1 GB RAM)              |
| **OS**          | Ubuntu 22.04 LTS                          |
| **Region**      | ap-south-1 (Mumbai)                       |
| **MySQL Port**  | 3306                                      |
| **GR Port**     | 33061                                     |

---

## 📊 Cluster Health Proof

### All 3 Nodes ONLINE

```sql
mysql> SELECT MEMBER_HOST, MEMBER_PORT, MEMBER_STATE, MEMBER_ROLE
       FROM performance_schema.replication_group_members;

+──────────────+─────────────+──────────────+─────────────+
| MEMBER_HOST  | MEMBER_PORT | MEMBER_STATE | MEMBER_ROLE |
+──────────────+─────────────+──────────────+─────────────+
| 10.0.1.122   |        3306 | ONLINE       | PRIMARY     |
| 10.0.1.180   |        3306 | ONLINE       | SECONDARY   |
| 10.0.1.235   |        3306 | ONLINE       | SECONDARY   |
+──────────────+─────────────+──────────────+─────────────+
3 rows in set (0.00 sec)
```

### Replication Verification

**Write on PRIMARY (10.0.1.122):**
```sql
mysql> CREATE DATABASE prathamesh_hukkeri_db;
mysql> USE prathamesh_hukkeri_db;
mysql> CREATE TABLE replication_proof (
           id INT PRIMARY KEY AUTO_INCREMENT,
           test_name VARCHAR(100),
           written_on VARCHAR(20),
           written_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
           status VARCHAR(20)
       );
mysql> INSERT INTO replication_proof (test_name, written_on, status)
       VALUES ('Write on PRIMARY - Replicated to SECONDARY', 'PRIMARY', 'SUCCESS');
```

**Read from SECONDARY (10.0.1.180) — Data Replicated ✅:**
```sql
mysql> SELECT * FROM prathamesh_hukkeri_db.replication_proof;

+────+──────────────────────────────────────────────+────────────+─────────────────────+─────────+
| id | test_name                                    | written_on | written_at          | status  |
+────+──────────────────────────────────────────────+────────────+─────────────────────+─────────+
|  1 | Write on PRIMARY - Replicated to SECONDARY   | PRIMARY    | 2026-02-07 17:25:00 | SUCCESS |
+────+──────────────────────────────────────────────+────────────+─────────────────────+─────────+
```

---

## 🛠️ Tools & Technologies

| Category          | Tool           | Purpose                                              |
|-------------------|----------------|------------------------------------------------------|
| **IaC**           | Terraform      | Provisioned EC2, VPC, Subnets, Security Groups       |
| **Automation**    | Ansible        | MySQL install, config, cluster bootstrap, node join   |
| **Database**      | MySQL 8.0.41   | Group Replication with automatic failover             |
| **Cloud**         | AWS            | EC2, VPC, Security Groups (ap-south-1)               |
| **OS**            | Ubuntu 22.04   | Base operating system on all 3 nodes                 |
| **Version Ctrl**  | Git / GitHub   | Source code management for Terraform & Ansible        |

---

## 📁 Project Structure

```
mysql-innodb-cluster/
├── terraform/
│   ├── main.tf                 # EC2 instances, VPC, Subnets, SG
│   ├── variables.tf            # Configurable parameters
│   ├── outputs.tf              # Instance IPs, connection info
│   └── terraform.tfvars        # Variable values
│
├── ansible/
│   ├── inventory/
│   │   └── hosts.ini           # Node IPs and groups
│   ├── playbook.yml            # Main playbook
│   ├── ansible.cfg             # Ansible configuration
│   └── roles/
│       └── mysql-cluster/
│           ├── tasks/
│           │   └── main.yml    # All tasks: install, config, cluster
│           ├── templates/
│           │   └── my.cnf.j2   # MySQL config template
│           └── vars/
│               └── main.yml    # Role variables
│
└── README.md                   # This documentation
```

---

## 🚀 Deployment Steps

### 1. Infrastructure Provisioning (Terraform)

```bash
cd terraform/
terraform init
terraform plan
terraform apply
```

**Provisioned Resources:**
- VPC with public subnet
- 3x EC2 t3.micro instances
- Security Group (ports: 22, 3306, 33061)
- SSH key pair for access

### 2. Cluster Configuration (Ansible)

```bash
cd ansible/

# Deploy Primary Node
ansible-playbook playbook.yml --limit mysql_primary -v

# Deploy Secondary Nodes
ansible-playbook playbook.yml --limit mysql_secondary -v
```

**Automated Tasks (21 per node):**
1. Create swap space (low-memory optimization)
2. Install MySQL 8.0 from official APT repo
3. Deploy optimized `my.cnf` configuration
4. Configure GTID-based replication
5. Create replication user
6. Install Group Replication plugin
7. Bootstrap cluster (primary) / Join cluster (secondaries)

---

## ⚙️ Key MySQL Configuration

```ini
[mysqld]
# Replication
gtid_mode                    = ON
enforce_gtid_consistency     = ON
log_bin                      = mysql-bin
binlog_format                = ROW
log_replica_updates          = ON
binlog_checksum              = NONE

# Group Replication
plugin_load_add              = group_replication.so
group_replication_group_name = aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee
group_replication_start_on_boot = OFF

# Low Memory Tuning (t3.micro = 1 GB RAM)
innodb_buffer_pool_size      = 128M
innodb_redo_log_capacity     = 100M
max_connections              = 50
```

---

## 🔄 Cluster Features

| Feature                  | Status |
|--------------------------|--------|
| Automatic Failover       | ✅     |
| Data Replication         | ✅     |
| Conflict Detection       | ✅     |
| GTID-based Replication   | ✅     |
| Crash Recovery           | ✅     |
| Read Scaling (secondaries) | ✅  |
| Single-Primary Mode      | ✅     |

---

## 🧪 Challenges Solved During Setup

| Challenge | Root Cause | Solution |
|-----------|-----------|----------|
| `ERROR 3092` - Server not configured properly | Missing `group_replication_group_name` in config file | Added all GR parameters to `innodb-cluster.cnf` |
| `Connection refused (111)` on recovery | Default `bind-address = 127.0.0.1` in `mysqld.cnf` | Changed to `0.0.0.0` and commented out default |
| `This member has more executed transactions` | Secondaries had local GTIDs not present in group | `RESET MASTER` on secondaries before joining |
| `Authentication requires secure connection` | `caching_sha2_password` plugin needs SSL | Recreated `repl` user with `mysql_native_password` |
| Low memory (1 GB RAM) | MySQL OOM on t3.micro | Created swap + tuned `innodb_buffer_pool_size = 128M` |

---

## 👨‍💻 Author

**Prathamesh Hukkeri**  
Database Engineer  

🔗 GitHub: [github.com/prathamesh04](https://github.com/prathamesh04)  
📅 Deployed: February 7, 2026  

---

## 📖 Additional Documentation

| Document | Description |
|---|---|
| [AURORA_MIGRATION_GUIDE.md](AURORA_MIGRATION_GUIDE.md) | In-depth guide covering Aurora architecture, Aurora Global Cluster, Write Forwarding, and MySQL Shell backup/restore & Dumper — prepared for the DB migration client review |

---

## 📜 License

This project is open source and available under the [MIT License](LICENSE).
