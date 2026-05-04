# REPLENIX

Material Requirements Planning (MRP) and inventory replenishment subsystem
for IBM i (OS/400). Implemented in ILE RPG (free-form), CL, and embedded
SQL.

## Overview

REPLENIX runs the nightly net-requirements cycle for a manufacturing
plant: it explodes multi-level bills of material, time-phases gross
demand against scheduled receipts and on-hand inventory, applies
lot-sizing rules, generates planned-order suggestions, and posts the
results to the suggestion queue used by the buyer workbench.

Key features:

* Multi-level BOM explosion with phantom and by-product handling
* Forecast aggregation across calendar weeks and planning buckets
* Lot-for-lot, fixed-order-quantity, EOQ and period-of-supply policies
* Safety-stock calculation from historical demand variance
* Reorder-point (ROP) calculation with service-level factor
* Planned purchase-order and planned manufacturing-order generation
* Audit log of every netting decision (commitment-controlled)
* Buyer dunning / expedite messages for late scheduled receipts

## Library structure

| Member type | Library | Purpose                                       |
|-------------|---------|-----------------------------------------------|
| `*MODULE`   | REPLENIX| Compiled RPG modules (one per source member)  |
| `*SRVPGM`   | REPLENIX| `MRPSVC`, `LOGSVC`, `VALSVC` service programs |
| `*PGM`      | REPLENIX| `RUNMRP`, `BLDREPL`, `PURGLOG` CL drivers     |
| `*FILE`     | REPLENIX| Item master, BOM, inventory, forecast, log    |

## Build

See `scripts/build.sh` for a cross-compile flow that uploads sources
via SSH/SFTP and invokes `CRTBNDRPG` / `CRTSQLRPGI` on the target LPAR.
The build is driven by `qcmdsrc/BLDREPL.CMDSRC`.

## Running

```
ADDLIBLE REPLENIX
CALL REPLENIX/RUNMRP PARM('PLANT01' '20260504')
```

The first parameter is the plant code; the second is the planning
horizon anchor date (CCYYMMDD). The job submits itself to the `MRPQ`
job queue and writes a completion message to `QSYSOPR`.

## Testing

`tests/` contains golden-master fixtures (CSV) and a small driver
written in Python that loads them through the `REPLEXP` SQL stored
procedure and diffs the resulting suggestion table against the
expected output.

## License

Proprietary. Internal use only.
