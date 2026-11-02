# prod

Requires: Landing Zone CMKs (+ DR replica keys when replication/backup copy are on), deletion protection, backup, and a legal/privacy decision on Textract region. `data_residency_cross_region_processing_approved = false` with `textract_region = eu-west-1` makes the plan fail until that decision is made (or Textract availability in af-south-1 is verified and `textract_region` changed). Object Lock defaults to GOVERNANCE; COMPLIANCE is a counsel decision. No production deployment evidence exists for this repository.
