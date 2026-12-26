"""Turn the Vivado reports in syn/reports/ into results/results.csv and a
Markdown table for the README.

Fmax is limited by two things, and the lower one wins:
  * setup timing:       1000 / (period - WNS)
  * minimum period of a primitive (DSP48E1, BUFG ...), seen as pulse-width
    slack WPWS:         1000 / (period - WPWS)
"""
import csv
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
REPORTS = ROOT / "syn" / "reports"
CSV_OUT = ROOT / "results" / "results.csv"
NAMES = {"cmul_4m": "4-mult", "cmul_4m_nopipe": "4-mult, no product reg", "cmul_3m": "3-mult"}


def read_info(folder):
    info = {}
    for line in (folder / "run_info.txt").read_text().splitlines():
        key, _, value = line.partition("=")
        info[key.strip()] = value.strip()
    return info


def table_value(text, label):
    match = re.search(rf"^\|\s*{label}\s*\|\s*(\d+)", text, re.MULTILINE)
    if not match:
        sys.exit(f"'{label}' not found in utilization report")
    return int(match.group(1))


def timing_summary(text):
    """WNS and WPWS from the 'Design Timing Summary' table."""
    lines = text.splitlines()
    for i, line in enumerate(lines):
        if "WNS(ns)" in line and "WPWS(ns)" in line:
            # 12 numbers: WNS TNS fail total | WHS THS fail total | WPWS TPWS fail total
            values = lines[i + 2].split()  # skip the dashed line
            return float(values[0]), float(values[8])
    sys.exit("Design Timing Summary not found")


def rtl_latency(design):
    text = (ROOT / "rtl" / f"{design}.vhd").read_text()
    return int(re.search(r"C_LATENCY\s*:\s*positive\s*:=\s*(\d+)", text).group(1))


def scrub_reports():
    """Remove the host name and absolute paths that Vivado writes into every
    report header, so the reports can be published."""
    for report in REPORTS.rglob("*.rpt"):
        text = report.read_text()
        clean = re.sub(r"^(\| Host\s*:).*$", r"\1 (removed)", text, flags=re.MULTILINE)
        clean = re.sub(r"-file \S*?(syn/reports/)", r"-file \1", clean)
        if clean != text:
            report.write_text(clean)


def collect():
    rows = []
    for folder in sorted(p for p in REPORTS.glob("cmul_*") if (p / "run_info.txt").exists()):
        info = read_info(folder)
        util = (folder / "utilization.rpt").read_text()
        wns, wpws = timing_summary((folder / "timing_summary.rpt").read_text())
        period = float(info["period_ns"])
        fmax = min(1000 / (period - wns), 1000 / (period - wpws))
        design, out_width = info["design"], int(info["out_width"])
        rows.append({
            "design": design,
            "out_width": out_width,
            "part": info["part"],
            "dsp48e1": table_value(util, "DSPs"),
            "lut": table_value(util, r"Slice LUTs\*?"),
            "ff": table_value(util, "Slice Registers"),
            "latency_cycles": rtl_latency(design),
            "wns_ns": wns,
            "wpws_ns": wpws,
            "fmax_mhz": round(fmax, 1),
            "correct_at_minus128": out_width >= 17,
            "vivado": info.get("vivado", ""),
        })
    order = list(NAMES)
    rows.sort(key=lambda r: (order.index(r["design"]), r["out_width"]))
    return rows


def main():
    scrub_reports()
    rows = collect()
    if not rows:
        sys.exit(f"no reports in {REPORTS}; run syn/run_vivado.tcl first")
    CSV_OUT.parent.mkdir(exist_ok=True)
    with CSV_OUT.open("w", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)

    print(f"Part {rows[0]['part']}, Vivado {rows[0]['vivado']}\n")
    print("| Design | Out bits | DSP48E1 | LUT | FF | Latency (cycles) | Fmax (MHz) | Correct at −128 corner |")
    print("|---|---|---|---|---|---|---|---|")
    for r in rows:
        print(f"| {NAMES[r['design']]} | {r['out_width']} | {r['dsp48e1']} | {r['lut']} | {r['ff']} "
              f"| {r['latency_cycles']} | {r['fmax_mhz']} | {'✓' if r['correct_at_minus128'] else '✗'} |")
    print(f"\nwritten: {CSV_OUT.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
