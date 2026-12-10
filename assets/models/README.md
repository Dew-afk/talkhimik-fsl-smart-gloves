# assets/models/ — optional shipped model (C4)

No model ships. Each person trains their own on the phone
(Collect → Train on this phone); it is saved in app storage
(`talkhimik_models/<person>/`) and always wins.

To ship a fallback anyway, put `ml/train.py` output here and rebuild
(`flutter clean` first when files are added or removed):

- `labels.json` — hand, input spec, class → word_id map, confidence floor.
- `weights.json` — MLP weights (normalization baked into layer 1).
- optional `labels_two.json` + `weights_two.json` — two-hand model.

With no model at all the app uses the C1 threshold rules.
