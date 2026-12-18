-- Score a run of the pipeline against Claude's readings of the same pages
-- (issue #496).
--
--   psql "$REPLICA_URL" -v cu=TABLE -v cl=TABLE -f scripts/pipeline-replica/score.sql
--
-- :cu and :cl are the citations_unlinked and citation_links tables to score:
-- eval.base_cu and eval.base_cl for the real database's rows as they were when
-- the replica was built, moml_citations.citations_unlinked and
-- moml_citations.citation_links for a run made on the replica.
--
-- The unit is a (page, case) pair: a page and a case linked from it, whatever
-- the citation and however many times. Recall is the share of the pairs Claude
-- linked that the pipeline also links; precision is the share of the
-- pipeline's pairs that Claude also linked. Comparing pairs, not citations,
-- needs no matching of one reading's citation to the other's, which the OCR
-- makes unreliable.
--
-- Claude's readings were informed by the pipeline's and are not ground truth:
-- a pair only one of them has is a disagreement, not a proven error. Read the
-- numbers as a measure of change between two runs, not as an accuracy.
--
-- Two sets are scored. "stephen" is every page of the editions of Stephen on
-- Pleading (moml_citations.llm_links, issue #439). "sample" is the random
-- pages of llm-sampler (issue #442), present when the replica was built with
-- --sampler. Stephen's readers recorded nothing on tables of cases and
-- indexes, where the pipeline rightly links, so only pages with a recorded
-- citation are scored there.
\set QUIET on
\pset pager off
select to_regclass('eval.s_cites') is not null as has_sample \gset
create temp table llm_t (set text, psmid text, pageid text, target text, status text);
insert into llm_t
  select 'stephen', psmid, pageid,
         coalesce('cap:' || cap_case_id, 'er:' || er_case_id, 'stub:' || stub_cite, 'code:' || code_reporter_id), status
  from moml_citations.llm_links where status like 'linked%';
create temp table pages (set text, psmid text, pageid text);
insert into pages select 'stephen', psmid, pageid from moml_citations.llm_pages where citation_count > 0;
\if :has_sample
insert into llm_t
  select 'sample', psmid, pageid, coalesce('cap:' || cap_case_id, 'er:' || er_case_id, 'stub:' || stub_cite), status
  from eval.s_cites where status like 'linked%';
insert into pages select 'sample', psmid, pageid from eval.s_pages;
\endif
create temp table llm_d as select distinct set, psmid, pageid, target, status from llm_t;
create temp table pipe_t as
  select p.set, cu.moml_treatise as psmid, cu.moml_page as pageid, cl.status, cl.match_tier,
         coalesce('cap:' || cl.cap_case_id, 'er:' || cl.er_case_id, 'stub:' || cl.stub_cite, 'code:' || cl.code_reporter_id) as target
  from :cu cu
  join :cl cl on cl.citation_id = cu.id
  join pages p on p.psmid = cu.moml_treatise and p.pageid = cu.moml_page;
create temp table pipe_d as
  select set, psmid, pageid, target, min(status) as status, min(match_tier) as tier
  from pipe_t where target is not null group by 1, 2, 3, 4;
\set QUIET off

\echo == detections of the pipeline on the pages scored
select set, count(*) as detections,
       count(*) filter (where status like 'linked%') as linked,
       count(*) filter (where status = 'no_match') as no_match,
       count(*) filter (where status like 'skipped%') as skipped
from pipe_t group by 1 order by 1;

\echo == recall: of the (page, case) pairs Claude linked, the share the pipeline links
select l.set, coalesce(l.status, 'all') as claude_linked_to, count(*) as pairs, count(p.target) as pipeline_has,
       round(100.0 * count(p.target) / count(*), 1) as recall_pct
from llm_d l left join pipe_d p using (set, psmid, pageid, target)
group by rollup (l.set, l.status) having l.set is not null order by l.set, l.status nulls last;

\echo == precision: of the pairs the pipeline links, the share Claude linked
select p.set, case when p.status = 'linked_stub' then 'stub' else 'source' end as pipeline_linked_to,
       count(*) as pairs, count(l.target) as claude_has, round(100.0 * count(l.target) / count(*), 1) as precision_pct
from pipe_d p left join llm_d l using (set, psmid, pageid, target) group by 1, 2 order by 1, 2;

\echo == precision by tier
select p.set, p.tier, count(*) as pairs, count(l.target) as claude_has,
       round(100.0 * count(l.target) / count(*), 1) as precision_pct
from pipe_d p left join llm_d l using (set, psmid, pageid, target) group by 1, 2 order by 1, 3 desc;
