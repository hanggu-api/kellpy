# CAD File Upload Procedure

## Overview
This document describes the technical procedure for uploading collected CAD files to a remote PostgreSQL database with data integrity verification and secure connection protocols.

## Architecture

```
┌─────────────┐     ┌──────────────────┐     ┌─────────────────┐
│  Source     │     │  Upload Script   │     │  Remote         │
│  Directory  │────▶│  (Python/async)  │────▶│  PostgreSQL     │
│  (CAD files)│     │                  │     │  Database       │
└─────────────┘     └──────────────────┘     └─────────────────┘
                           │
                           ▼
                    ┌──────────────────┐
                    │  Integrity       │
                    │  Verification    │
                    │  (SHA-256)       │
                    └──────────────────┘
```

## Components

### 1. Upload Script (`upload_cad_files.py`)
- **Language**: Python 3.10+ with asyncio
- **Database Driver**: asyncpg (async PostgreSQL driver)
- **Concurrency**: Configurable parallel uploads with semaphore control
- **Progress**: Real-time progress bars with tqdm

### 2. Configuration (`cad_upload_config.yaml`)
- Database connection parameters
- File type filters
- Upload behavior settings
- Metadata extraction options

### 3. Wrapper Script (`upload_cad_files.sh`)
- Environment setup
- Virtual environment management
- CLI argument handling

## Connection Protocols

### PostgreSQL Connection
| Parameter | Value | Description |
|-----------|-------|-------------|
| Protocol | PostgreSQL Wire Protocol v3 | Native asyncpg implementation |
| SSL/TLS | Required (verify-full) | Certificate validation |
| Connection Pool | 5-20 connections | asyncpg pool with health checks |
| Timeouts | Connect: 30s, Command: 60s | Configurable |

### SSL/TLS Configuration
```yaml
ssl_mode: "verify-full"  # Options:
# disable      - No SSL
# allow        - SSL if server supports
# prefer       - SSL preferred
# require      - SSL required (no cert verification)
# verify-ca    - Verify CA certificate
# verify-full  - Verify CA + hostname (RECOMMENDED)
```

### Connection String Format
```
postgresql://user:password@host:port/database?sslmode=verify-full
```

## Data Integrity Measures

### 1. Checksum Verification (SHA-256)
- **Algorithm**: SHA-256 (cryptographically secure)
- **Calculation**: Streaming (8KB chunks) for memory efficiency
- **Verification**: Pre-upload and post-upload validation
- **Duplicate Detection**: Database-level unique constraint on checksum

### 2. File Validation
```python
# Pre-upload checks
- File exists and is readable
- File size > 0
- Extension in allowed list
- Checksum matches calculated value
- Not a duplicate (by checksum)
```

### 3. Database Constraints
```sql
-- Unique constraint prevents duplicate uploads
CREATE UNIQUE INDEX idx_cad_files_checksum ON cad_files(checksum);

-- Status tracking
upload_status: pending | completed | failed

-- Audit trail
created_at, updated_at, uploaded_at timestamps
```

### 4. Transaction Safety
- Each file insert is atomic
- Session tracking for batch operations
- Rollback on failure with status updates

## Supported CAD Formats

| Extension | Format | Metadata Extraction |
|-----------|--------|---------------------|
| .dwg | AutoCAD Drawing | Version detection |
| .dxf | Drawing Exchange | Version, header info |
| .dgn | MicroStation | Basic |
| .stp/.step | STEP (ISO 10303) | Header, schema, description |
| .iges/.igs | IGES | Basic |
| .sat/.sab | ACIS SAT | Basic |
| .prt/.asm | Creo Parametric | Basic |
| .sldprt/.sldasm | SolidWorks | Basic |
| .ipt/.iam | Inventor | Basic |
| .catpart/.catproduct | CATIA | Basic |
| .3dm | Rhino | Basic |
| .skp | SketchUp | Basic |
| .obj/.stl | Mesh formats | Basic |

## Installation

### Prerequisites
- Python 3.10+
- PostgreSQL 13+ (remote)
- Network access to database (port 5432)

### Setup
```bash
# 1. Clone/copy scripts to target machine
cp -r tools/ /target/location/

# 2. Run setup (creates venv, installs deps)
cd /target/location/tools
./upload_cad_files.sh --setup

# 3. Configure
cp cad_upload_config.yaml cad_upload_config.local.yaml
# Edit cad_upload_config.local.yaml with your settings

# 4. Set database password (secure)
export DB_PASSWORD="your-secure-password"
```

## Usage

### Basic Usage
```bash
# Using config file
./upload_cad_files.sh -s /data/cad_projects -c cad_upload_config.local.yaml

# Using database URL
./upload_cad_files.sh -s /data/cad_files -u "postgresql://user:pass@db.example.com:5432/cad_db"

# Using individual parameters
./upload_cad_files.sh -s /data/cad_files \
  -h db.example.com -d cad_archive -U uploader \
  --ssl-mode verify-full
```

### Advanced Options
```bash
# High-performance upload (more parallelism)
./upload_cad_files.sh -s /data/cad_files -j 8 -b 100

# Skip verification (faster, less safe)
./upload_cad_files.sh -s /data/cad_files --no-verify

# Verbose logging
./upload_cad_files.sh -s /data/cad_files -v
```

### Environment Variables
```bash
export DB_PASSWORD="secret"           # Database password
export CAD_SOURCE_DIR="/default/path" # Default source
export CAD_UPLOAD_CONFIG="/path/config.yaml"  # Default config
```

## Database Schema

### Tables Created Automatically
```sql
-- Main file registry
CREATE TABLE cad_files (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    filename VARCHAR(500) NOT NULL,
    file_path VARCHAR(1000) NOT NULL,
    file_size BIGINT NOT NULL,
    checksum VARCHAR(128) NOT NULL,      -- SHA-256 hex
    file_type VARCHAR(50) NOT NULL,      -- Extension without dot
    metadata JSONB DEFAULT '{}',         -- Extracted metadata
    upload_status VARCHAR(20) DEFAULT 'pending',
    upload_id VARCHAR(100),              -- Session reference
    uploaded_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ DEFAULT NOW(),
    updated_at TIMESTAMPTZ DEFAULT NOW()
);

-- Upload session tracking
CREATE TABLE upload_sessions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    session_id VARCHAR(100) UNIQUE NOT NULL,
    source_directory VARCHAR(1000) NOT NULL,
    total_files INTEGER DEFAULT 0,
    successful_uploads INTEGER DEFAULT 0,
    failed_uploads INTEGER DEFAULT 0,
    started_at TIMESTAMPTZ DEFAULT NOW(),
    completed_at TIMESTAMPTZ,
    status VARCHAR(20) DEFAULT 'running'  -- running | completed | failed
);
```

### Indexes
```sql
CREATE INDEX idx_cad_files_checksum ON cad_files(checksum);
CREATE INDEX idx_cad_files_filename ON cad_files(filename);
CREATE INDEX idx_cad_files_upload_status ON cad_files(upload_status);
CREATE INDEX idx_cad_files_uploaded_at ON cad_files(uploaded_at);
CREATE INDEX idx_upload_sessions_session_id ON upload_sessions(session_id);
```

## Monitoring & Verification

### Real-time Progress
```
Uploading CAD files:  45%|████▌     | 225/500 [02:15<02:45, 1.65it/s]
```

### Log Output
```
2026-01-15 10:30:45 - INFO - Starting upload session: upload_20260115_103045
2026-01-15 10:30:45 - INFO - Found 500 CAD files to process
2026-01-15 10:30:46 - INFO - Uploaded: drawing_001.dwg (2048576 bytes)
2026-01-15 10:30:47 - INFO - Skipping duplicate: drawing_002.dwg (checksum match)
2026-01-15 10:35:12 - INFO - Upload complete: {'total': 500, 'success': 498, 'failed': 0, 'skipped': 2}
```

### Post-Upload Verification Queries
```sql
-- Verify all files uploaded
SELECT upload_status, COUNT(*) 
FROM cad_files 
WHERE upload_id = 'your-session-id' 
GROUP BY upload_status;

-- Check for failures
SELECT filename, file_path, upload_status 
FROM cad_files 
WHERE upload_status = 'failed';

-- Verify integrity (compare checksums)
SELECT COUNT(*) as total, 
       COUNT(CASE WHEN checksum IS NOT NULL THEN 1 END) as with_checksum
FROM cad_files;

-- Session summary
SELECT * FROM upload_sessions WHERE session_id = 'your-session-id';
```

## Error Handling

### Retry Logic
- **Max Retries**: 3 (configurable)
- **Backoff**: Exponential (2s, 4s, 8s)
- **Retryable Errors**: Connection timeout, deadlock, transient network

### Error Categories
| Category | Action |
|----------|--------|
| Checksum mismatch | Log, mark failed, continue |
| Duplicate file | Skip, increment counter |
| Connection lost | Retry with backoff |
| Permission denied | Log, mark failed, continue |
| Disk full | Abort batch, alert |

### Recovery Procedure
```bash
# 1. Check failed files
psql -c "SELECT filename FROM cad_files WHERE upload_status = 'failed';"

# 2. Re-run with same session (idempotent)
./upload_cad_files.sh -s /data/cad_files -c config.yaml

# 3. Or force re-upload specific files
# (modify script to accept file list)
```

## Security Considerations

### Credentials Management
- **Never** hardcode passwords in config files
- Use environment variables: `DB_PASSWORD`
- Or use secret manager (AWS Secrets Manager, HashiCorp Vault)
- Config file uses `${DB_PASSWORD}` placeholder

### Network Security
- Enforce `sslmode=verify-full` in production
- Use VPN/private network for database access
- Restrict database firewall to uploader IPs
- Rotate credentials regularly

### File Access
- Run with minimal required permissions
- Read-only access to source directory
- No execute permissions needed on CAD files

## Performance Tuning

### For Large Datasets (>10,000 files)
```yaml
upload:
  batch_size: 200
  parallel_uploads: 8
  chunk_size: 2097152  # 2MB
```

### Database Optimization
```sql
-- Increase work_mem for large batches
SET work_mem = '256MB';

-- Disable synchronous commit for bulk loads (if durability allows)
SET synchronous_commit = off;

-- Increase max_connections if needed
```

### Network Optimization
- Use connection pooling (PgBouncer) for high concurrency
- Enable TCP keepalive
- Consider jumbo frames (MTU 9000) on local network

## Troubleshooting

### Common Issues

| Issue | Solution |
|-------|----------|
| Connection refused | Check host, port, firewall, SSL mode |
| Authentication failed | Verify username/password, check pg_hba.conf |
| SSL error | Check certificates, try `sslmode=require` |
| Out of memory | Reduce `parallel_uploads`, `batch_size` |
| Slow uploads | Increase parallelism, check network latency |
| Duplicate key error | Normal (idempotent), check `skipped` count |

### Debug Mode
```bash
./upload_cad_files.sh -s /data/cad_files -v --log-level DEBUG
```

### Log Files
- Console output: Real-time progress
- File log: `cad_upload_YYYYMMDD_HHMMSS.log` (full debug)

## Maintenance

### Regular Tasks
- Monitor `upload_sessions` table for stuck sessions
- Archive old sessions (>90 days)
- Verify checksums periodically: `ANALYZE cad_files;`
- Update statistics: `VACUUM ANALYZE cad_files;`

### Backup
```bash
# Backup upload metadata only
pg_dump -t cad_files -t upload_sessions cad_archive > cad_metadata_backup.sql
```

## Support

For issues or enhancements:
1. Check logs in `cad_upload_*.log`
2. Verify database connectivity independently
3. Test with small file subset first
4. Review configuration against this documentation

## License
Internal use only. Part of CAD archive automation toolkit.