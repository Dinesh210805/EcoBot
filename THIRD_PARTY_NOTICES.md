# Third-party notices

EcoBot uses or adapts the work below. Files copied from another project keep their original
copyright header. Files ported to another language say so in their first comment, together
with what changed.

| Work | Used for | Licence | Source |
|---|---|---|---|
| flutter_edge_ai / flutter_gemma (© Sasha Denisov) | LLM and embedding runtime, model downloads, vector store | MIT | https://github.com/DenisovAV/flutter_gemma |
| flutter_gemma example app (© Sasha Denisov) | `services/model_download_service.dart` → `GemmaModelInstaller.download`; `services/auth_token_service.dart` → `HfTokenStore` (keystore instead of prefs); `model_download_screen.dart` → `ModelsScreen` (adapted) | MIT | `example/lib/` in the repository above |
| Google AI Edge Gallery (© Google LLC) | Model allowlist schema, download gating, HF OAuth pattern (ported from Kotlin, not copied) | Apache-2.0 | https://github.com/google-ai-edge/gallery |
| Gemma 4 E2B / E4B weights | On-device classifier, downloaded at runtime | Gemma Terms of Use | https://ai.google.dev/gemma/terms |
| EmbeddingGemma 2 Text 270M weights | On-device retrieval embeddings, downloaded at runtime | Apache-2.0 | https://huggingface.co/litert-community/embeddinggemma-2-text-270m-litert-lm |
| CPCB list of authorised e-waste dismantlers/recyclers (as on 2023-06-08) | Facility names and addresses in the data pack (`data/cpcb_recyclers.csv`) | Government of India publication | https://www.ndmc.gov.in/pdf/cpcb_approved_list_of_e-waste_recyclers_dismantler.pdf |
| All India Pincode Directory (Department of Posts, Government of India) | Facility locations, derived offline (`scraping/geocode_facilities.py`) | Government Open Data License – India | https://www.indiapost.gov.in/vas/pages/findpincode.aspx |
| IndiaPIN (© 2022 Harshvardhan) | The republished pincode directory with latitude and longitude | MIT | https://github.com/harshvardhaniimi/IndiaPIN |
| Swachh Bharat Mission Urban waste facilities (sbmurban.org), collected by DataMeet and ramSeraph/indian_facilities | Public waste places in Nearby (`data/facilities_sbm.csv`, built by `scraping/build_sbm_places.py`) | CC0 1.0, attribution asked | https://huggingface.co/datasets/therajasekhar/india-public-waste-management |
| Guide sources: SWM Rules 2026, NDMC and Chintan, Swachh Bharat Mission Urban, CDSCO, PIB, US EPA, US FDA | Facts behind the in-app guides (`data/guides/guides.json`). The text is our own wording; each guide links its sources | Each publisher's terms | Listed per guide in the app |
| OpenStreetMap map tiles (© OpenStreetMap contributors) | The Nearby map, only when online; attribution shown on the map | ODbL (data), tile usage policy | https://www.openstreetmap.org/copyright |
| Earth911 recycling guides (© Earth911, Inc.) | Source articles for `data/processed/disposal_guides.json`. Each was distilled by an LLM into short, reworded disposal facts mapped to CPCB categories. The articles themselves are not redistributed (`data/raw/earth911/` is git-ignored) | Earth911 terms of use | https://earth911.com/recycling-guide/ |
| JetBrains Mono (© 2020 The JetBrains Mono Project Authors) | Headings, labels and numbers, bundled in `ecobot_app/assets/fonts/` | SIL OFL 1.1 | https://github.com/JetBrains/JetBrainsMono |
| Lucide icons (© 2026 Lucide Icons and Contributors; parts from Feather, © 2013-2023 Cole Bemis) | The app's icons, cut down to the ones used: `ecobot_app/assets/fonts/EcoIcons.ttf`. Font file from `lucide_icons_flutter` 4.0.5 (© 2024 vqhapp, MIT) | ISC (Lucide), MIT (Feather) | https://lucide.dev/license |

Apache-2.0 works: modified files carry a notice of change. If an upstream NOTICE file exists,
its contents are reproduced in the app's About → Licences screen (Flutter's `LicenseRegistry`).
