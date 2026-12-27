# Data

Everything the app knows starts here. `python scripts/build_pack.py` checks these files and writes them into one
file, `ecobot_app/assets/pack/pack.json`. Bump `data/pack/pack_version.txt` whenever you change one.

| File | What it is | Where it comes from | How to change it |
|---|---|---|---|
| `guides/guides.json` | 16 how-to guides with their sources | Written for EcoBot from the SWM Rules 2026, NDMC and Chintan, Swachh Bharat Mission, CDSCO, PIB, US EPA and US FDA | By hand. Every guide needs a source link; update `checked` after re-reading them |
| `processed/india_specific.json` | Indian items, with Hindi and Hinglish names | Written for EcoBot; no source recorded per row | By hand |
| `processed/disposal_guides.json` | 64 disposal notes | Distilled from Earth911 articles by a language model, then corrected (see below) | By hand |
| `processed/env_facts.json`, `processed/product_kb.json` | Facts and brand packaging the model reads | Written for EcoBot, rule numbers in `source` | By hand |
| `waste_items.csv` | Common items with aliases | Written for EcoBot; no source recorded per row | By hand |
| `pack/keyword_rules.json` | Word → item, used when the model gives no answer | Written for EcoBot | By hand |
| `pack/resolutions.json` | Which category wins when two files disagree | Written for EcoBot | By hand |
| `facilities.csv` | 15 places | Entered by hand | By hand |
| `facilities_cpcb.csv` | 551 authorised e-waste recyclers | CPCB list of 2023-06-08, placed by pincode | `python scraping/geocode_facilities.py` |
| `facilities_sbm.csv` | 8,247 public waste places | Swachh Bharat Mission Urban, collected by DataMeet (CC0 1.0) | `python scraping/build_sbm_places.py` |
| `finetuning/v2/` | Training, validation and test rows | Built from the files above | `python scripts/finetune/build_dataset.py` |
| `failure_set.json`, `finetuning/train.jsonl`, `finetuning/test.jsonl` | Version 1 rows, still an input to version 2 | Earlier model runs | Don't edit |

## Known limits

- **Places:** the Swachh Bharat Mission list has no phone numbers or opening hours, and some sites may not take waste
  from the public. The app says so. Building waste points and dry waste centres are most of it.
- **CPCB recyclers** are placed by pincode or town, not by street: 87% are within 50 km of the true spot (n = 150).
- **Item notes have no source per row**, unlike the guides. Rows found to disagree with the 2026 rules were corrected on 2026-12-27.
- **Earth911:** the 64 disposal notes began as Earth911 articles about the United States and were reworded. The
  articles are not in this repo. Replacing them with Indian sources is open work.
- **Adding a row** to `processed/*.json` reshuffles `finetuning/v2/test.jsonl`, so earlier accuracy numbers no
  longer compare. Changing a row's text does not.

Licences are in [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md).
