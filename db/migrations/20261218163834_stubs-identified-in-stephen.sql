-- migrate:up
SET ROLE = law_admin;

-- Add the cases Claude identified in Stephen on Pleading that have no stub to
-- the stub registry, and link its readings to them (issue #464).
--
-- A reader of Stephen (issue #439) links a citation to a stub only when the
-- registry already holds one at the case's first page. A case it identified
-- by name, volume, reporter and page in a reporter no source holds, with no
-- stub at that page, was recorded as no_match with the reading kept. The
-- registry is rebuilt from the pipeline's misses (make db-stubs), which mints
-- a stub only for a cite the corpus makes five times, so most of these would
-- never get one.
--
-- These are the 40 such cases: every no_match row of moml_citations.llm_links
-- that carries a case name, a volume and a page, is not a pin cite, and is in
-- a reporter held only as stubs (Dowling's Practice Cases and their new
-- series, Lutwyche, Scott and Scott's New Reports, Harrison & Wollaston, the
-- Pennsylvania County Court Reports, the Law Journal's Queen's Bench, the
-- Times Law Reports). 143 citations across the editions cite them.
--
-- Left out, as the issue says: the year books, which have no volume; cites
-- into reporters a source does hold, where the miss is a gap in the source
-- (Willes, Plowden, 14 East, Keble; issue #459); reporters with no row; and
-- six cites with no case named (a reporter's or an editor's note).
--
-- Each stub gets the case's name in legalhist.stub_case_metadata, as the
-- readers recorded it. That is also what keeps it: make db-stubs does not
-- prune a stub that has metadata, or one a row of llm_links points at.
--
-- Three cases are cited at more than one page across the editions, a misprint
-- or a pin cite. Each has one stub, at the page most editions print or the
-- lowest, and every reading of the case is linked to it:
--   Miley v. Walls        1 Dowl. 618 (and 648)
--   Hart v. Proudfoot     8 Dowl. 306 (and 360)
--   Smith v. Jennings     9 Dowl. 155 (and 156, 162)

INSERT INTO legalhist.stub_cases (cite, reporter_standard, volume, page)
VALUES
  ('1 Dowl. 501'       , 'Dowl.'      ,  1,  501),  -- Thorpe v. Hook; 2 citations
  ('1 Dowl. 618'       , 'Dowl.'      ,  1,  618),  -- Miley v. Walls; 14 citations
  ('2 Dowl. 257'       , 'Dowl.'      ,  2,  257),  -- Hart v. Dally; 4 citations
  ('3 Dowl. 193'       , 'Dowl.'      ,  3,  193),  -- Ansell v. Smith; 3 citations
  ('3 Dowl. 408'       , 'Dowl.'      ,  3,  408),  -- Miller v. Miller; 3 citations
  ('3 Dowl. 551'       , 'Dowl.'      ,  3,  551),  -- Roberts v. Spurr; 2 citations
  ('3 Dowl. 564'       , 'Dowl.'      ,  3,  564),  -- Wilkinson v. Small; 3 citations
  ('3 Dowl. 779'       , 'Dowl.'      ,  3,  779),  -- Ross v. Robeson; 3 citations
  ('4 Dowl. 311'       , 'Dowl.'      ,  4,  311),  -- Morgan v. Ruddock; 5 citations
  ('4 Dowl. 415'       , 'Dowl.'      ,  4,  415),  -- Noel v. Boyd; 3 citations
  ('4 Dowl. 585'       , 'Dowl.'      ,  4,  585),  -- Browne v. Daubeny; 3 citations
  ('5 Dowl. 41'        , 'Dowl.'      ,  5,   41),  -- Cole v. Le Stouf; 1 citation
  ('5 Dowl. 84'        , 'Dowl.'      ,  5,   84),  -- Smith v. Smith; 6 citations
  ('5 Dowl. 306'       , 'Dowl.'      ,  5,  306),  -- Berridge v. Priestley; 2 citations
  ('5 Dowl. 521'       , 'Dowl.'      ,  5,  521),  -- Whitmore v. Nicholls; 2 citations
  ('6 Dowl. 313'       , 'Dowl.'      ,  6,  313),  -- Brook v. Finch; 2 citations
  ('6 Dowl. 473'       , 'Dowl.'      ,  6,  473),  -- Handford v. Handford; 4 citations
  ('6 Dowl. 496'       , 'Dowl.'      ,  6,  496),  -- Curtis v. Marquis of Headfort; 2 citations
  ('7 Dowl. 555'       , 'Dowl.'      ,  7,  555),  -- Hodges v. Diley; 2 citations
  ('8 Dowl. 306'       , 'Dowl.'      ,  8,  306),  -- Hart v. Proudfoot; 5 citations
  ('8 Dowl. 309'       , 'Dowl.'      ,  8,  309),  -- Sewell v. Dale; 2 citations
  ('8 Dowl. 598'       , 'Dowl.'      ,  8,  598),  -- Harvey v. Hewitt; 3 citations
  ('8 Dowl. 622'       , 'Dowl.'      ,  8,  622),  -- Jackson v. Robinson; 2 citations
  ('8 Dowl. 773'       , 'Dowl.'      ,  8,  773),  -- Fraser v. Newton; 2 citations
  ('9 Dowl. 155'       , 'Dowl.'      ,  9,  155),  -- Smith v. Jennings; 4 citations
  ('9 Dowl. 957'       , 'Dowl.'      ,  9,  957),  -- Roffey v. Shoobridge; 2 citations
  ('9 Dowl. 984'       , 'Dowl.'      ,  9,  984),  -- Knight v. Thynne; 2 citations
  ('9 Dowl. 1019'      , 'Dowl.'      ,  9, 1019),  -- Wheatley v. Golney; 3 citations
  ('1 Dowl. N.S. 33'   , 'Dowl. N.S.' ,  1,   33),  -- Alstrop v. Sexton; 2 citations
  ('1 Dowl. N.S. 317'  , 'Dowl. N.S.' ,  1,  317),  -- Davis v. Dunn; 3 citations
  ('2 Har. & W. 58'    , 'Har. & W.'  ,  2,   58),  -- Alcock v. Taylor; 3 citations
  ('26 L.J.K.B. 126'   , 'L.J.K.B.'   , 26,  126),  -- Cazneau v. Morris; 1 citation
  ('1 Lutw. 8'         , 'Lutw.'      ,  1,    8),  -- Walford v. Savil; 5 citations
  ('1 Lutw. 665'       , 'Lutw.'      ,  1,  665),  -- Ladd v. Garrod; 12 citations
  ('2 Lutw. 1625'      , 'Lutw.'      ,  2, 1625),  -- Walters v. Hodges; 18 citations
  ('11 Pa. C.C. 205'   , 'Pa. C.C.'   , 11,  205),  -- Re McHugh's Estate; 2 citations
  ('3 Scott 769'       , 'Scott'      ,  3,  769),  -- Wilks v. Dodd; 2 citations
  ('6 Scott 406'       , 'Scott'      ,  6,  406),  -- Verbecke v. Pearse; 2 citations
  ('4 Scott N. R. 368' , 'Scott N. R.',  4,  368),  -- Parry v. Watts; 1 citation
  ('11 T.L.R. 335'     , 'T.L.R.'     , 11,  335)   -- Flood v. Jackson; 1 citation
ON CONFLICT (cite) DO NOTHING;

INSERT INTO legalhist.stub_case_metadata (cite, party_names)
VALUES
  ('1 Dowl. 501'       , 'Thorpe v. Hook'),
  ('1 Dowl. 618'       , 'Miley v. Walls'),
  ('2 Dowl. 257'       , 'Hart v. Dally'),
  ('3 Dowl. 193'       , 'Ansell v. Smith'),
  ('3 Dowl. 408'       , 'Miller v. Miller'),
  ('3 Dowl. 551'       , 'Roberts v. Spurr'),
  ('3 Dowl. 564'       , 'Wilkinson v. Small'),
  ('3 Dowl. 779'       , 'Ross v. Robeson'),
  ('4 Dowl. 311'       , 'Morgan v. Ruddock'),
  ('4 Dowl. 415'       , 'Noel v. Boyd'),
  ('4 Dowl. 585'       , 'Browne v. Daubeny'),
  ('5 Dowl. 41'        , 'Cole v. Le Stouf'),
  ('5 Dowl. 84'        , 'Smith v. Smith'),
  ('5 Dowl. 306'       , 'Berridge v. Priestley'),
  ('5 Dowl. 521'       , 'Whitmore v. Nicholls'),
  ('6 Dowl. 313'       , 'Brook v. Finch'),
  ('6 Dowl. 473'       , 'Handford v. Handford'),
  ('6 Dowl. 496'       , 'Curtis v. Marquis of Headfort'),
  ('7 Dowl. 555'       , 'Hodges v. Diley'),
  ('8 Dowl. 306'       , 'Hart v. Proudfoot'),
  ('8 Dowl. 309'       , 'Sewell v. Dale'),
  ('8 Dowl. 598'       , 'Harvey v. Hewitt'),
  ('8 Dowl. 622'       , 'Jackson v. Robinson'),
  ('8 Dowl. 773'       , 'Fraser v. Newton'),
  ('9 Dowl. 155'       , 'Smith v. Jennings'),
  ('9 Dowl. 957'       , 'Roffey v. Shoobridge'),
  ('9 Dowl. 984'       , 'Knight v. Thynne'),
  ('9 Dowl. 1019'      , 'Wheatley v. Golney'),
  ('1 Dowl. N.S. 33'   , 'Alstrop v. Sexton'),
  ('1 Dowl. N.S. 317'  , 'Davis v. Dunn'),
  ('2 Har. & W. 58'    , 'Alcock v. Taylor'),
  ('26 L.J.K.B. 126'   , 'Cazneau v. Morris'),
  ('1 Lutw. 8'         , 'Walford v. Savil'),
  ('1 Lutw. 665'       , 'Ladd v. Garrod'),
  ('2 Lutw. 1625'      , 'Walters v. Hodges'),
  ('11 Pa. C.C. 205'   , 'Re McHugh''s Estate'),
  ('3 Scott 769'       , 'Wilks v. Dodd'),
  ('6 Scott 406'       , 'Verbecke v. Pearse'),
  ('4 Scott N. R. 368' , 'Parry v. Watts'),
  ('11 T.L.R. 335'     , 'Flood v. Jackson')
ON CONFLICT (cite) DO NOTHING;

-- The readings, by page and position on it. A row is changed only while it is
-- still unlinked.
UPDATE moml_citations.llm_links l
SET status = 'linked_stub', stub_cite = v.stub_cite
FROM (VALUES
  ('19005764100', '02980', 12, '1 Dowl. 618'),
  ('19005764100', '03760',  2, '1 Lutw. 665'),
  ('19005764100', '01270',  2, '2 Lutw. 1625'),
  ('19005765000', '04300', 11, '11 Pa. C.C. 205'),
  ('19005765000', '05380',  1, '1 Dowl. 501'),
  ('19005765700', '04190', 12, '1 Dowl. 618'),
  ('19005765700', '01000', 10, '1 Dowl. N.S. 317'),
  ('19005765700', '01290',  5, '1 Dowl. N.S. 33'),
  ('19005765700', '00880', 11, '2 Dowl. 257'),
  ('19005765700', '01790',  6, '2 Har. & W. 58'),
  ('19005765700', '01880',  2, '2 Lutw. 1625'),
  ('19005765700', '03870', 13, '3 Dowl. 193'),
  ('19005765700', '01640',  3, '3 Dowl. 408'),
  ('19005765700', '00470',  3, '3 Dowl. 551'),
  ('19005765700', '02790',  2, '3 Dowl. 564'),
  ('19005765700', '01490', 14, '3 Dowl. 779'),
  ('19005765700', '00930',  2, '3 Scott 769'),
  ('19005765700', '01800',  1, '4 Dowl. 311'),
  ('19005765700', '02290',  4, '4 Dowl. 415'),
  ('19005765700', '01640',  1, '4 Dowl. 585'),
  ('19005765700', '01010', 22, '4 Scott N. R. 368'),
  ('19005765700', '01490',  7, '5 Dowl. 306'),
  ('19005765700', '01490',  8, '5 Dowl. 521'),
  ('19005765700', '03850',  7, '5 Dowl. 84'),
  ('19005765700', '01140', 20, '5 Dowl. 84'),
  ('19005765700', '02470',  4, '6 Dowl. 313'),
  ('19005765700', '00970', 18, '6 Dowl. 473'),
  ('19005765700', '02470',  5, '6 Dowl. 473'),
  ('19005765700', '01850',  3, '6 Dowl. 496'),
  ('19005765700', '01490',  9, '6 Scott 406'),
  ('19005765700', '00930',  1, '7 Dowl. 555'),
  ('19005765700', '03740',  3, '8 Dowl. 306'),
  ('19005765700', '01770',  1, '8 Dowl. 309'),
  ('19005765700', '01090',  8, '8 Dowl. 598'),
  ('19005765700', '01640',  2, '8 Dowl. 622'),
  ('19005765700', '01770',  2, '8 Dowl. 773'),
  ('19005765700', '00710',  5, '9 Dowl. 1019'),
  ('19005765700', '00870',  3, '9 Dowl. 155'),
  ('19005765700', '00860',  1, '9 Dowl. 155'),
  ('19005765700', '00970',  4, '9 Dowl. 957'),
  ('19005765700', '01290',  4, '9 Dowl. 984'),
  ('19005773800', '03740', 12, '1 Dowl. 618'),
  ('19005773800', '00960', 10, '1 Dowl. N.S. 317'),
  ('19005773800', '04880',  2, '1 Lutw. 665'),
  ('19005773800', '02350',  5, '26 L.J.K.B. 126'),
  ('19005773800', '01670',  2, '2 Lutw. 1625'),
  ('19005773800', '01400',  4, '3 Dowl. 779'),
  ('19005773800', '03310',  2, '8 Dowl. 306'),
  ('19005773800', '01040',  4, '8 Dowl. 598'),
  ('19005773800', '00680',  5, '9 Dowl. 1019'),
  ('19005781000', '02980', 12, '1 Dowl. 618'),
  ('19005781000', '03760',  2, '1 Lutw. 665'),
  ('19005781000', '01270',  2, '2 Lutw. 1625'),
  ('19005784900', '02980', 12, '1 Dowl. 618'),
  ('19005784900', '03760',  2, '1 Lutw. 665'),
  ('19005784900', '01270',  2, '2 Lutw. 1625'),
  ('19005785400', '03250', 12, '1 Dowl. 618'),
  ('19005785400', '04170',  2, '1 Lutw. 665'),
  ('19005785400', '01440',  2, '2 Lutw. 1625'),
  ('19005816500', '00760',  3, '1 Lutw. 8'),
  ('19005816500', '01720',  2, '2 Lutw. 1625'),
  ('19005840400', '03240', 12, '1 Dowl. 618'),
  ('19005840400', '01430',  2, '2 Lutw. 1625'),
  ('19005903700', '00900',  1, '2 Dowl. 257'),
  ('19005903700', '01820',  1, '4 Dowl. 311'),
  ('19005903700', '03450',  4, '8 Dowl. 306'),
  ('19005904300', '05230', 12, '1 Dowl. 618'),
  ('19005904300', '01280',  9, '1 Dowl. N.S. 317'),
  ('19005904300', '01630',  5, '1 Dowl. N.S. 33'),
  ('19005904300', '06380',  2, '1 Lutw. 665'),
  ('19005904300', '01130',  8, '2 Dowl. 257'),
  ('19005904300', '02210',  4, '2 Har. & W. 58'),
  ('19005904300', '02310',  2, '2 Lutw. 1625'),
  ('19005904300', '04820', 13, '3 Dowl. 193'),
  ('19005904300', '02070',  3, '3 Dowl. 408'),
  ('19005904300', '00610',  3, '3 Dowl. 551'),
  ('19005904300', '03440',  2, '3 Dowl. 564'),
  ('19005904300', '01890',  4, '3 Dowl. 779'),
  ('19005904300', '01180',  2, '3 Scott 769'),
  ('19005904300', '02220',  1, '4 Dowl. 311'),
  ('19005904300', '02820', 13, '4 Dowl. 415'),
  ('19005904300', '02070',  1, '4 Dowl. 585'),
  ('19005904300', '01880', 12, '5 Dowl. 306'),
  ('19005904300', '01880', 13, '5 Dowl. 521'),
  ('19005904300', '01440', 18, '5 Dowl. 84'),
  ('19005904300', '04790',  2, '5 Dowl. 84'),
  ('19005904300', '03050',  4, '6 Dowl. 313'),
  ('19005904300', '01240',  9, '6 Dowl. 473'),
  ('19005904300', '03050',  5, '6 Dowl. 473'),
  ('19005904300', '02270',  4, '6 Dowl. 496'),
  ('19005904300', '01880', 14, '6 Scott 406'),
  ('19005904300', '01180',  1, '7 Dowl. 555'),
  ('19005904300', '04640',  3, '8 Dowl. 306'),
  ('19005904300', '02180',  4, '8 Dowl. 309'),
  ('19005904300', '01390',  5, '8 Dowl. 598'),
  ('19005904300', '02070',  2, '8 Dowl. 622'),
  ('19005904300', '02180',  5, '8 Dowl. 773'),
  ('19005904300', '00910',  1, '9 Dowl. 1019'),
  ('19005904300', '01110',  3, '9 Dowl. 155'),
  ('19005904300', '01100',  1, '9 Dowl. 155'),
  ('19005904300', '01230', 12, '9 Dowl. 957'),
  ('19005904300', '01630',  4, '9 Dowl. 984'),
  ('19005940200', '00990',  3, '1 Lutw. 8'),
  ('19005940200', '02350',  2, '2 Lutw. 1625'),
  ('19005967100', '05070',  9, '1 Dowl. 618'),
  ('19005967100', '06190',  2, '1 Lutw. 665'),
  ('19005967100', '02150',  1, '2 Har. & W. 58'),
  ('19005967100', '02240',  2, '2 Lutw. 1625'),
  ('19005967100', '04680', 13, '3 Dowl. 193'),
  ('19005967100', '02020',  2, '3 Dowl. 408'),
  ('19005967100', '03350',  2, '3 Dowl. 564'),
  ('19005967100', '02150',  4, '4 Dowl. 311'),
  ('19005967100', '02750', 10, '4 Dowl. 415'),
  ('19005967100', '02020',  1, '4 Dowl. 585'),
  ('19005967100', '04800',  8, '5 Dowl. 41'),
  ('19005967100', '04650',  7, '5 Dowl. 84'),
  ('19005967100', '01410',  4, '5 Dowl. 84'),
  ('19007986500', '04700', 12, '1 Dowl. 618'),
  ('19007986500', '05860',  2, '1 Lutw. 665'),
  ('19007986500', '01970',  2, '2 Lutw. 1625'),
  ('hathi00002', '00840',  3, '1 Lutw. 8'),
  ('hathi00002', '01800',  2, '2 Lutw. 1625'),
  ('hathi00003', '03360', 12, '1 Dowl. 618'),
  ('hathi00003', '04280',  2, '1 Lutw. 665'),
  ('hathi00003', '01550',  2, '2 Lutw. 1625'),
  ('hathi00004', '03040', 12, '1 Dowl. 618'),
  ('hathi00004', '03820',  2, '1 Lutw. 665'),
  ('hathi00004', '01330',  2, '2 Lutw. 1625'),
  ('hathi00005', '03040', 12, '1 Dowl. 618'),
  ('hathi00005', '03820',  2, '1 Lutw. 665'),
  ('hathi00005', '01330',  2, '2 Lutw. 1625'),
  ('hathi00006', '03040', 12, '1 Dowl. 618'),
  ('hathi00006', '03820',  2, '1 Lutw. 665'),
  ('hathi00006', '01330',  2, '2 Lutw. 1625'),
  ('hathi00008', '01020',  2, '2 Dowl. 257'),
  ('hathi00008', '01990',  1, '4 Dowl. 311'),
  ('hathi00008', '03830',  4, '8 Dowl. 306'),
  ('hathi00009', '01120',  3, '1 Lutw. 8'),
  ('hathi00010', '01140',  3, '1 Lutw. 8'),
  ('hathi00013', '04690', 11, '11 Pa. C.C. 205'),
  ('hathi00013', '01910',  3, '11 T.L.R. 335'),
  ('hathi00013', '05850',  1, '1 Dowl. 501'),
  ('hathi00013', '03460',  2, '2 Lutw. 1625')
) AS v(psmid, pageid, seq, stub_cite)
WHERE l.psmid = v.psmid AND l.pageid = v.pageid AND l.seq = v.seq AND l.status = 'no_match';

-- migrate:down
SET ROLE = law_admin;

UPDATE moml_citations.llm_links SET status = 'no_match', stub_cite = NULL
WHERE status = 'linked_stub' AND stub_cite IN (
  '1 Dowl. 501', '1 Dowl. 618', '2 Dowl. 257', '3 Dowl. 193', '3 Dowl. 408', '3 Dowl. 551', '3 Dowl. 564',
  '3 Dowl. 779', '4 Dowl. 311', '4 Dowl. 415', '4 Dowl. 585', '5 Dowl. 41', '5 Dowl. 84', '5 Dowl. 306',
  '5 Dowl. 521', '6 Dowl. 313', '6 Dowl. 473', '6 Dowl. 496', '7 Dowl. 555', '8 Dowl. 306', '8 Dowl. 309',
  '8 Dowl. 598', '8 Dowl. 622', '8 Dowl. 773', '9 Dowl. 155', '9 Dowl. 957', '9 Dowl. 984', '9 Dowl. 1019',
  '1 Dowl. N.S. 33', '1 Dowl. N.S. 317', '2 Har. & W. 58', '26 L.J.K.B. 126', '1 Lutw. 8', '1 Lutw. 665',
  '2 Lutw. 1625', '11 Pa. C.C. 205', '3 Scott 769', '6 Scott 406', '4 Scott N. R. 368', '11 T.L.R. 335');

DELETE FROM legalhist.stub_case_metadata WHERE cite IN (
  '1 Dowl. 501', '1 Dowl. 618', '2 Dowl. 257', '3 Dowl. 193', '3 Dowl. 408', '3 Dowl. 551', '3 Dowl. 564',
  '3 Dowl. 779', '4 Dowl. 311', '4 Dowl. 415', '4 Dowl. 585', '5 Dowl. 41', '5 Dowl. 84', '5 Dowl. 306',
  '5 Dowl. 521', '6 Dowl. 313', '6 Dowl. 473', '6 Dowl. 496', '7 Dowl. 555', '8 Dowl. 306', '8 Dowl. 309',
  '8 Dowl. 598', '8 Dowl. 622', '8 Dowl. 773', '9 Dowl. 155', '9 Dowl. 957', '9 Dowl. 984', '9 Dowl. 1019',
  '1 Dowl. N.S. 33', '1 Dowl. N.S. 317', '2 Har. & W. 58', '26 L.J.K.B. 126', '1 Lutw. 8', '1 Lutw. 665',
  '2 Lutw. 1625', '11 Pa. C.C. 205', '3 Scott 769', '6 Scott 406', '4 Scott N. R. 368', '11 T.L.R. 335');

-- A stub the pipeline's own links point at by now is one make db-stubs would
-- have made too, and stays.
DELETE FROM legalhist.stub_cases s WHERE s.cite IN (
  '1 Dowl. 501', '1 Dowl. 618', '2 Dowl. 257', '3 Dowl. 193', '3 Dowl. 408', '3 Dowl. 551', '3 Dowl. 564',
  '3 Dowl. 779', '4 Dowl. 311', '4 Dowl. 415', '4 Dowl. 585', '5 Dowl. 41', '5 Dowl. 84', '5 Dowl. 306',
  '5 Dowl. 521', '6 Dowl. 313', '6 Dowl. 473', '6 Dowl. 496', '7 Dowl. 555', '8 Dowl. 306', '8 Dowl. 309',
  '8 Dowl. 598', '8 Dowl. 622', '8 Dowl. 773', '9 Dowl. 155', '9 Dowl. 957', '9 Dowl. 984', '9 Dowl. 1019',
  '1 Dowl. N.S. 33', '1 Dowl. N.S. 317', '2 Har. & W. 58', '26 L.J.K.B. 126', '1 Lutw. 8', '1 Lutw. 665',
  '2 Lutw. 1625', '11 Pa. C.C. 205', '3 Scott 769', '6 Scott 406', '4 Scott N. R. 368', '11 T.L.R. 335')
  AND NOT EXISTS (SELECT 1 FROM moml_citations.citation_links cl WHERE cl.stub_cite = s.cite)
  AND NOT EXISTS (SELECT 1 FROM opinion_citations.citation_links cl WHERE cl.stub_cite = s.cite);
