#!/usr/bin/env bash

# Use the first argument as target directory, or default to "batches"
target_dir="${1:-batches}"

# Student configuration
maintainer_id="241008808"
high_value_limit=900
CARD_NUMBER=4111-2222-3333-4444

# Verify that the target directory exists
if [[ ! -d "$target_dir" ]]; then
  echo "Error: Directory '$target_dir' does not exist." >&2
  exit 1
fi

# Collect all CSV files in the target directory using an indexed array
shopt -s nullglob
csv_files=("$target_dir"/*.csv)
shopt -u nullglob

if (( ${#csv_files[@]} == 0 )); then
  echo "Error: No CSV files found in '$target_dir'." >&2
  exit 1
fi

# Initialize overall counters
total_tx=0
approved_volume=0
total_issues=0
high_value_tx=0

# Initialize associative arrays for per-category totals
declare -A cat_tx
declare -A cat_approved
declare -A cat_issues

# Loop through each CSV file and process every transaction row
for filepath in "${csv_files[@]}"; do
  while IFS=, read -r tx_id category status amount || [[ -n "$tx_id" ]]; do
    # Skip empty lines
    if [[ -z "$tx_id" ]]; then
      continue
    fi

    # Initialize category entries if seen for the first time
    cat_tx["$category"]=$(( ${cat_tx["$category"]:-0} + 1 ))
    cat_approved["$category"]=${cat_approved["$category"]:-0}
    cat_issues["$category"]=${cat_issues["$category"]:-0}

    total_tx=$(( total_tx + 1 ))

    if [[ "$status" == "APPROVED" ]]; then
      approved_volume=$(( approved_volume + amount ))
      cat_approved["$category"]=$(( ${cat_approved["$category"]} + amount ))
    elif [[ "$status" == "FLAGGED" || "$status" == "DECLINED" ]]; then
      total_issues=$(( total_issues + 1 ))
      cat_issues["$category"]=$(( ${cat_issues["$category"]} + 1 ))
    fi

    # Count transactions strictly greater than the high-value limit
    if (( amount > high_value_limit )); then
      high_value_tx=$(( high_value_tx + 1 ))
    fi
  done < "$filepath"
done

# Print the Markdown summary report
echo "# Payment Ledger Audit Report"
echo "-Maintainer ID: $maintainer_id"
echo "-Total Transactions: $total_tx"
echo "-Approved Volume: \$$approved_volume"
echo "-Flagged or Declined: $total_issues"
echo "-High-Value Transactions (>$high_value_limit): $high_value_tx"
echo ""
echo "## Breakdown by Category"

# Print category breakdown sorted alphabetically
for category in "${!cat_tx[@]}"; do
  issues=${cat_issues["$category"]}
  if (( issues > 0 )); then
    badge="REVIEW"
  else
    badge="CLEAR"
  fi
  echo "-$category: ${cat_tx["$category"]} transactions (\$${cat_approved["$category"]} approved, $issues issues) [$badge]"
done | sort
