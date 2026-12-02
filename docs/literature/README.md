# Literature

Created by Ponraj, 2026-11-02.

**This folder: background literature for the research article.** `DOWNLOAD_LOG.md` and `downloaded.csv` list 150
open-access papers (climate scenarios, bias correction, attribution, crop modelling, resilience) downloaded from
OpenAlex in July 2026. They contain no DSSAT coefficient values and were not used for the calibration. The PDFs are on
the cluster in `<PKG_ROOT>/literature/pdf` and are not shared with the code.

**Literature for the genetic coefficients** is elsewhere: 27 source links for DSSAT calibrations of West African
cultivars (14 of them verified, see the check below), compiled in the project workbook `Variety_data.xlsx`, with the values and source links in
`data/coefficients/literature_cultivars.csv` (191 values, 21 cultivars, 26 sources) and
`data/coefficients/literature_ranges_supplement.csv` (cassava, Okoma et al. 2025). The ranges used in the calibration
are in `config/revised_coefficient_intervals.csv` of the cluster package.

## Check of the coefficient sources (2026-11-02)

Every source link in `literature_cultivars.csv` and the supplement was looked up in OpenAlex
(`coefficient_sources_check.csv`, one row per link with title, journal, year and status):

- 14 of 27 links are real DSSAT or crop-model papers on the crop concerned.
- 11 links point to unrelated papers (for example maize-legume intercropping, okra, citrus stakeholders, cattle) and
  2 links do not exist. These 13 links are consecutive DOIs of a real source (the DOI was increased by one for each
  further cultivar), and they carry 52 of the 191 coefficient values (13 cultivars with 4 values each).
- The values on these 13 links may come from the real paper with the first DOI of the series (one paper often reports
  several cultivars) or may not be from any paper. Until they are checked against the real papers, treat them as
  unverified. The literature range used in the literature rounds (`literature_envelope.csv`, the minimum to maximum
  of the cultivar values, made by `scripts/73_literature_coefficient_screen.R`) partly rested on them.

The open-access PDFs of the real sources are in `PIK_Crop_Modeling/research_article/references/coefficient_sources`
(Ponraj's project folder) and on the cluster in `<PKG_ROOT>/literature/coefficient_sources`.

## Unrelated entries removed (2026-11-02)

At Ponraj's request the 52 values whose source links point to unrelated or non-existent papers were removed from
`data/coefficients/literature_cultivars.csv` (139 values remain). The original table is kept as
`data/coefficients/literature_cultivars_before_source_check_2026-11-02.csv`.

Two of the real sources were checked against their PDFs and match exactly: Obatanpa maize (Front. Plant Sci. 2017,
Table 1: P1 280, P5 750, G2 591, G3 7.5) and the cassava ranges of Okoma et al. 2025.

Effect on the literature range (minimum to maximum of the cultivar values; `literature_range_before_after.csv`):
rice and cassava are unchanged; maize G3 and all coefficients of pearl millet and sorghum become narrower. The final
calibration was made with the old range, so with the corrected range 43 of 156 maize provinces, 146 of 148 pearl
millet provinces and 157 of 159 sorghum provinces have at least one coefficient outside it. Many of the removed
values may still come from the first, real paper of each DOI series (for example the four Senegal millet varieties);
checking those papers may restore them.

## Values checked against the papers and restored (2026-11-02)

Every source that can be read openly was checked table by table (`coefficient_values_verification.csv`, one row per
cultivar with its status):

- Confirmed and restored with the correct paper link (28 values, 7 cultivars): maize 2014 TZE Y (Heliyon 2023),
  SAMMAZ-16 (Agronomy 2020), Obatanpa Ghana (Agronomy 2019, Table 3); pearl millet SL 28, SL 423, Thialack 2 (CABI
  Agric. Biosci. 2025); sorghum CSM335 (Agric. Syst. 2020).
- Verified as they were: maize Obatanpa (Front. Plant Sci. 2017), TZEEY-SRBC5, Brico, SAMMAZ-15; pearl millet Souna 3;
  all 63 rice values of the 21 Senegal cultivars (Agron. Sustain. Dev. 2021, Supplementary Table S1).
- Corrected: sorghum ICSVII had the values of an "improved" virtual cultivar and a wrong G1 (1.2 instead of 21.0); it now
  has the calibrated values of Table 2 (P1 470, P5 620, G1 21.0, G2 7.0); CSM335 likewise uses its calibrated values.
  The maize entry of Front. Environ. Sci. 2019 (Benin) is cultivar DMR-ESR-W, not Obatanpa (values unchanged).
- Still removed, papers not openly accessible: pearl millet ZATIB, HKP, H80-10 GR (J. Crop Improv. 2022; the cultivars
  are in the paper, the table could not be read) and sorghum CSM63E, Fedda, IS15401 (Eur. J. Agron. 2018).
- Real sources whose values could not be checked (not openly accessible): cassava, 4 cultivars (Agron. J. 2021),
  sorghum CSM335 (Eur. J. Agron. 2018) and Cv. local (Field Crops Res. 2017), pearl millet CIVT (J. Crop Improv. 2022),
  maize Pioneer (Reg. Environ. Change 2019).

The table now has 167 values. Effect on the literature range against the final calibration: maize is back to the
original range (0 of 156 provinces outside); sorghum 41 of 159 provinces outside (P1 and P5); pearl millet still 145 of
148 outside, mainly P5 (range now 210-326; the removed Niger cultivars carried the low P5 values of 115-121). Reading the
J. Crop Improv. 2022 millet paper (library access) would settle pearl millet.

PDFs of the checked papers: `research_article/references/coefficient_sources` (Ponraj's project folder; open-access
copies, including the rice supplement and the HAL copy of Agric. Syst. 2020).

## Sharing: links only (2026-11-02)

The papers themselves are not shared. `LITERATURE_URLS.csv` lists every paper with its link (14 coefficient sources and
the 150 background papers: crop, cultivars, verification status, title, journal, year, DOI, link, open access or not,
alternative link), so everyone downloads them on their own. On the cluster it is in `<PKG_ROOT>/literature`
together with `coefficient_values_verification.csv`. Note: the cassava source Agron. J. 2021 is a study in Jamaica, not
West Africa.

How the literature entered the calibration: round 1 used the published cultivars as candidate parameter sets; round 2
used no literature; rounds 3 to 6 kept the coefficients inside the literature range. 84 of 147 sorghum and 63 of 168
pearl millet round-1 literature candidates came from values that were later removed or corrected; 12 final pearl millet
provinces use exactly the values of HKP (7), ZATIB (4) or H80-10 GR (1), whose paper (J. Crop Improv. 2022) still has to
be checked.
