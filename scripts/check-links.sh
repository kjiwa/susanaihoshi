#!/bin/sh
# Scan HTML files in a static site directory for broken local assets and stale external links.
# Exits 0 on completed scan; exits non-zero on usage or runtime dependency errors.
set -eu

readonly CURL_CONNECT_TIMEOUT=10
readonly CURL_MAX_TIME=20
readonly USER_AGENT="Mozilla/5.0 (compatible; susanaihoshi-link-check/1.0)"

_usage() {
  echo "Usage: $0 [site-dir]" >&2
  exit 2
}

_require_cmd() {
  _rc_cmd="$1"
  if ! command -v "$_rc_cmd" >/dev/null 2>&1; then
    echo "Error: required command not found: $_rc_cmd" >&2
    exit 1
  fi
}

_extract_links() {
  _el_dir="$1"
  awk '
    function emit(_target,    _n, _parts) {
      if (_target == "") return
      _n = split(FILENAME, _parts, "/")
      printf "%s\t%s\n", _parts[_n], _target
    }
    BEGIN { IGNORECASE = 1 }
    {
      _line = $0
      while (match(_line, /(href|src)[[:space:]]*=[[:space:]]*"[^"]*"/) ||
             match(_line, /(href|src)[[:space:]]*=[[:space:]]*\x27[^\x27]*\x27/)) {
        _tok = substr(_line, RSTART, RLENGTH)
        _line = substr(_line, RSTART + RLENGTH)
        sub(/^(href|src)[[:space:]]*=[[:space:]]*["\x27]/, "", _tok)
        sub(/["\x27]$/, "", _tok)
        emit(_tok)
      }
      _line = $0
      while (match(_line, /srcset[[:space:]]*=[[:space:]]*"[^"]*"/)) {
        _tok = substr(_line, RSTART, RLENGTH)
        _line = substr(_line, RSTART + RLENGTH)
        sub(/^[^"]*"/, "", _tok)
        sub(/"$/, "", _tok)
        _count = split(_tok, _candidates, ",")
        for (_i = 1; _i <= _count; _i++) {
          split(_candidates[_i], _fields, " ")
          emit(_fields[1])
        }
      }
    }
  ' "$_el_dir"/*.html
}

_decode_local_path() {
  _dlp_raw="$1"
  _dlp_clean=$(printf '%s' "$_dlp_raw" | sed 's/#.*//; s/?.*//; s/^\.\///; s/%20/ /g; s/%26/\&/g')
  printf '%s' "$_dlp_clean"
}

_check_local() {
  _cl_dir="$1"
  _cl_links_file="$2"
  _cl_missing_file="$3"

  : > "$_cl_missing_file"
  while IFS='	' read -r _cl_page _cl_target; do
    case "$_cl_target" in
      http://*|https://*|mailto:*|javascript:*|\#*)
        continue
        ;;
    esac
    _cl_rel=$(_decode_local_path "$_cl_target")
    if [ -z "$_cl_rel" ]; then
      continue
    fi
    if [ ! -e "$_cl_dir/$_cl_rel" ]; then
      printf '%s\t%s\n' "$_cl_target" "$_cl_page" >> "$_cl_missing_file"
    fi
  done < "$_cl_links_file"
}

_aggregate_external() {
  _ae_links_file="$1"
  _ae_ext_file="$2"

  awk -F'\t' '
    $2 ~ /^https?:\/\// {
      _u = $2
      _p = $1
      if (!(_u in _seen)) {
        _seen[_u] = 1
        _pages[_u] = _p
        _order[++_count] = _u
      } else if (index("," _pages[_u] ",", "," _p ",") == 0) {
        _pages[_u] = _pages[_u] "," _p
      }
    }
    END {
      for (_i = 1; _i <= _count; _i++) {
        _u = _order[_i]
        printf "%s\t%s\n", _u, _pages[_u]
      }
    }
  ' "$_ae_links_file" > "$_ae_ext_file"
}

_probe_url() {
  _pu_url="$1"
  _pu_out=""
  if ! _pu_out=$(curl -sS -L --connect-timeout "$CURL_CONNECT_TIMEOUT" --max-time "$CURL_MAX_TIME" \
    -A "$USER_AGENT" -o /dev/null -w "%{http_code} %{url_effective}" "$_pu_url" 2>/dev/null); then
    printf '000 %s' "$_pu_url"
    return 0
  fi
  printf '%s' "$_pu_out"
}

_check_external() {
  _ce_ext_file="$1"
  _ce_broken_file="$2"
  _ce_manual_file="$3"
  _ce_redirect_file="$4"
  _ce_ok_file="$5"

  : > "$_ce_broken_file"
  : > "$_ce_manual_file"
  : > "$_ce_redirect_file"
  : > "$_ce_ok_file"

  while IFS='	' read -r _ce_url _ce_pages; do
    _ce_res=$(_probe_url "$_ce_url")
    _ce_code="${_ce_res%% *}"
    _ce_final="${_ce_res#* }"

    case "$_ce_code" in
      2[0-9][0-9])
        if [ "$_ce_final" != "$_ce_url" ]; then
          printf '%s\t%s\t%s\t%s\n' "$_ce_code" "$_ce_url" "$_ce_final" "$_ce_pages" >> "$_ce_redirect_file"
        else
          printf '%s\t%s\t%s\n' "$_ce_code" "$_ce_url" "$_ce_pages" >> "$_ce_ok_file"
        fi
        ;;
      403|405|429|999)
        printf '%s\t%s\t%s\t%s\n' "$_ce_code" "$_ce_url" "$_ce_final" "$_ce_pages" >> "$_ce_manual_file"
        ;;
      *)
        printf '%s\t%s\t%s\t%s\n' "$_ce_code" "$_ce_url" "$_ce_final" "$_ce_pages" >> "$_ce_broken_file"
        ;;
    esac
  done < "$_ce_ext_file"
}

_print_section() {
  _ps_title="$1"
  _ps_file="$2"
  _ps_mode="$3"

  echo "=== $_ps_title ==="
  if [ ! -s "$_ps_file" ]; then
    echo "(none)"
    echo ""
    return 0
  fi

  case "$_ps_mode" in
    local)
      sort -u "$_ps_file" | while IFS='	' read -r _ps_target _ps_page; do
        printf 'MISSING\t%s\t[%s]\n' "$_ps_target" "$_ps_page"
      done
      ;;
    status_final)
      while IFS='	' read -r _ps_code _ps_url _ps_final _ps_pages; do
        if [ "$_ps_final" != "$_ps_url" ]; then
          printf '%s\t%s -> %s\t[%s]\n' "$_ps_code" "$_ps_url" "$_ps_final" "$_ps_pages"
        else
          printf '%s\t%s\t[%s]\n' "$_ps_code" "$_ps_url" "$_ps_pages"
        fi
      done < "$_ps_file"
      ;;
    ok)
      while IFS='	' read -r _ps_code _ps_url _ps_pages; do
        printf '%s\t%s\t[%s]\n' "$_ps_code" "$_ps_url" "$_ps_pages"
      done < "$_ps_file"
      ;;
  esac
  echo ""
}

_count_lines() {
  _cln_file="$1"
  wc -l < "$_cln_file" | tr -d ' '
}

main() {
  if [ "$#" -gt 1 ]; then
    _usage
  fi
  _main_dir="${1:-_site}"
  if [ ! -d "$_main_dir" ]; then
    echo "Error: directory not found: $_main_dir" >&2
    exit 1
  fi

  _require_cmd curl
  _require_cmd awk
  _require_cmd sed
  _require_cmd sort

  _main_tmp=$(mktemp -d "${TMPDIR:-/tmp}/check-links.XXXXXX")
  trap 'rm -rf "$_main_tmp"' EXIT

  _main_links="$_main_tmp/links.tsv"
  _main_missing="$_main_tmp/missing.tsv"
  _main_ext="$_main_tmp/ext.tsv"
  _main_broken="$_main_tmp/broken.tsv"
  _main_manual="$_main_tmp/manual.tsv"
  _main_redirect="$_main_tmp/redirect.tsv"
  _main_ok="$_main_tmp/ok.tsv"

  _extract_links "$_main_dir" > "$_main_links"
  _check_local "$_main_dir" "$_main_links" "$_main_missing"
  _aggregate_external "$_main_links" "$_main_ext"
  _check_external "$_main_ext" "$_main_broken" "$_main_manual" "$_main_redirect" "$_main_ok"

  _print_section "BROKEN" "$_main_broken" status_final
  _print_section "MANUAL_CHECK" "$_main_manual" status_final
  _print_section "REDIRECT" "$_main_redirect" status_final
  _print_section "MISSING_LOCAL" "$_main_missing" local
  _print_section "OK" "$_main_ok" ok

  echo "=== SUMMARY ==="
  printf 'external_total=%s broken=%s manual_check=%s redirect=%s ok=%s missing_local=%s\n' \
    "$(_count_lines "$_main_ext")" \
    "$(_count_lines "$_main_broken")" \
    "$(_count_lines "$_main_manual")" \
    "$(_count_lines "$_main_redirect")" \
    "$(_count_lines "$_main_ok")" \
    "$(_count_lines "$_main_missing")"
}

main "$@"
