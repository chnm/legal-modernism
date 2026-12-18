#!/usr/bin/env python3
"""Load a local run of llm-sampler (issue #442) into the replica.

    load-sample.py SAMPLER_DIR REPLICA_URL

SAMPLER_DIR is the directory llm-sampler writes: results/<psmid>/<pageid>.json,
one record for each page read. The records stay out of Git and out of the real
database; this puts them in the replica's eval.s_pages and eval.s_cites, which
score.sql reads.
"""
import csv
import glob
import json
import os
import subprocess
import sys
import tempfile


def val(d, key):
    v = d.get(key)
    if v is None:
        return ""
    if isinstance(v, bool):
        return "t" if v else "f"
    return v


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    sampler, url = sys.argv[1], sys.argv[2]
    files = sorted(glob.glob(os.path.join(sampler, "results", "*", "*.json")))
    if not files:
        sys.exit(f"no records under {sampler}/results")

    tmp = tempfile.mkdtemp(prefix="pipeline-replica-")
    pages_csv, cites_csv = os.path.join(tmp, "pages.csv"), os.path.join(tmp, "cites.csv")
    with open(pages_csv, "w", newline="") as pf, open(cites_csv, "w", newline="") as cf:
        pages, cites = csv.writer(pf), csv.writer(cf)
        for f in files:
            with open(f) as fh:
                d = json.load(fh)
            citations = d.get("citations") or []
            pages.writerow([d["psmid"], d["pageid"], val(d, "year"), val(d, "jurisdiction"), d.get("batch", ""), len(citations)])
            for c in citations:
                cites.writerow([
                    d["psmid"], d["pageid"], c["seq"], c["raw"], val(c, "case_name"), val(c, "volume"),
                    val(c, "reporter_abbr"), val(c, "reporter_standard"), val(c, "page"), val(c, "pipeline"),
                    val(c, "status"), val(c, "cap_case_id"), val(c, "er_case_id"), val(c, "stub_cite"), val(c, "link_how"),
                ])

    sql = f"""
create schema if not exists eval;
drop table if exists eval.s_pages, eval.s_cites;
create table eval.s_pages (psmid text, pageid text, year int, jurisdiction text, batch int, n_cites int, primary key (psmid, pageid));
create table eval.s_cites (psmid text, pageid text, seq int, raw text, case_name text, volume int, reporter_abbr text,
  reporter_standard text, page int, pipeline text, status text, cap_case_id bigint, er_case_id text, stub_cite text,
  link_how text, primary key (psmid, pageid, seq));
\\copy eval.s_pages from '{pages_csv}' with (format csv, force_null (year, jurisdiction, batch))
\\copy eval.s_cites from '{cites_csv}' with (format csv, force_null (case_name, volume, reporter_abbr, reporter_standard, page, pipeline, status, cap_case_id, er_case_id, stub_cite, link_how))
"""
    env = dict(os.environ, PGOPTIONS="-c client_min_messages=warning")
    subprocess.run(["psql", url, "-q", "-X", "-v", "ON_ERROR_STOP=1"], input=sql, text=True, check=True, env=env)
    print(f"  eval.s_pages: {len(files)} pages read by llm-sampler")


if __name__ == "__main__":
    main()
