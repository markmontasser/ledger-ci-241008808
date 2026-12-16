#!/usr/bin/env bash

# Global failure counter across all 5 CI quality gate phases
failures=0

# Phase 1: Verify required directories and files exist
check_structure() {
  local required_dirs=("batches" "scripts" "tests/sample_batches")
  local required_file="tests/expected_output.txt"
  local dir
  local structure_ok=1

  for dir in "${required_dirs[@]}"; do
    if [[ ! -d "$dir" ]]; then
      echo "[FAIL] Missing required directory: $dir"
      failures=$(( failures + 1 ))
      structure_ok=0
    fi
  done

  if [[ ! -f "$required_file" ]]; then
    echo "[FAIL] Missing required file: $required_file"
    failures=$(( failures + 1 ))
    structure_ok=0
  fi

  if (( structure_ok == 1 )); then
    echo "[PASS] Project structure check passed."
  fi
}

# Phase 2: Verify script shebangs, execute permissions, and bash syntax
check_scripts() {
  local script_files
  local script
  local first_line
  local scripts_ok=1

  shopt -s nullglob
  script_files=(scripts/*.sh)
  shopt -u nullglob

  if (( ${#script_files[@]} == 0 )); then
    echo "[FAIL] No .sh scripts found in scripts/."
    failures=$(( failures + 1 ))
    return
  fi

  for script in "${script_files[@]}"; do
    IFS= read -r first_line < "$script"
    if [[ "$first_line" != "#!/usr/bin/env bash" && "$first_line" != "#!/bin/bash" ]]; then
      echo "[FAIL] $script: Invalid or missing bash shebang."
      failures=$(( failures + 1 ))
      scripts_ok=0
    fi

    if [[ ! -x "$script" ]]; then
      echo "[FAIL] $script: Missing execute permission."
      failures=$(( failures + 1 ))
      scripts_ok=0
    fi

    if ! bash -n "$script"; then
      echo "[FAIL] $script: Syntax check failed."
      failures=$(( failures + 1 ))
      scripts_ok=0
    fi
  done

  if (( scripts_ok == 1 )); then
    echo "[PASS] Script hygiene and syntax checks passed."
  fi
}

# Phase 3: Scan batches/ and scripts/ for hardcoded secrets
check_secrets() {
  local matches
  local grep_exit

  matches=$(grep -rnE --exclude="check_ledger.sh" "(CARD_NUMBER=|CVV=|SECRET_KEY=)" batches/ scripts/)
  grep_exit=$?

  if (( grep_exit == 0 )); then
    echo "[FAIL] Hardcoded secret pattern detected:"
    echo "$matches"
    failures=$(( failures + 1 ))
  elif (( grep_exit == 1 )); then
    echo "[PASS] Secret scan passed (no secrets found)."
  else
    echo "[FAIL] Secret scan encountered an error while running grep."
    failures=$(( failures + 1 ))
  fi
}

# Phase 4: Validate CSV schema and values in batches/
check_batches() {
  local csv_files
  local csv_file
  local row_num
  local tx_id category status amount extra
  local batches_ok=1

  shopt -s nullglob
  csv_files=(batches/*.csv)
  shopt -u nullglob

  if (( ${#csv_files[@]} == 0 )); then
    echo "[FAIL] No CSV files found in batches/."
    failures=$(( failures + 1 ))
    return
  fi

  for csv_file in "${csv_files[@]}"; do
    if [[ ! -s "$csv_file" ]]; then
      echo "[FAIL] $csv_file is empty."
      failures=$(( failures + 1 ))
      batches_ok=0
      continue
    fi

    row_num=0
    while IFS=, read -r tx_id category status amount extra || [[ -n "$tx_id" ]]; do
      row_num=$(( row_num + 1 ))

      # Verify exactly 4 non-empty columns
      if [[ -z "$tx_id" || -z "$category" || -n "$extra" ]]; then
        echo "[FAIL] $csv_file line $row_num: Expected exactly 4 non-empty columns."
        failures=$(( failures + 1 ))
        batches_ok=0
        continue
      fi

      # Verify STATUS is one of the allowed values
      if [[ ! "$status" =~ ^(APPROVED|DECLINED|FLAGGED)$ ]]; then
        echo "[FAIL] $csv_file line $row_num: Invalid status '$status'."
        failures=$(( failures + 1 ))
        batches_ok=0
      fi

      # Verify AMOUNT is a positive integer
      if [[ ! "$amount" =~ ^[0-9]+$ ]] || (( amount <= 0 )); then
        echo "[FAIL] $csv_file line $row_num: Invalid amount '$amount'."
        failures=$(( failures + 1 ))
        batches_ok=0
      fi
    done < "$csv_file"
  done

  if (( batches_ok == 1 )); then
    echo "[PASS] Batch CSV schema validation passed."
  fi
}

# Phase 5: Compare generated sample report against expected_output.txt
check_functional_test() {
  local diff_output

  if diff_output=$(diff -u <(./scripts/generate_ledger.sh tests/sample_batches) tests/expected_output.txt); then
    echo "[PASS] Functional test passed."
  else
    echo "[FAIL] Functional test failed (output does not match expected_output.txt):"
    echo "$diff_output"
    failures=$(( failures + 1 ))
  fi
}

# Run all 5 phases
check_structure
check_scripts
check_secrets
check_batches
check_functional_test

# Print final result and exit with proper status code
if (( failures == 0 )); then
  echo "RESULT: ALL CHECKS PASSED!"
  exit 0
else
  echo "RESULT: $failures CHECK(S) FAILED!" >&2
  exit 1
fi
