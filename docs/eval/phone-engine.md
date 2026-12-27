# The engine on a phone

How fast Gemma 4 E2B runs on one phone, and which settings help. This is speed only; accuracy is measured on a laptop
(`windows-benchmark.md`).

**Device:** OnePlus CPH2661, Android 16. **Model:** stock Gemma 4 E2B `.litertlm` (2.6 GB), on the GPU, context 2048, 3 notes.
**Date:** 27 December 2026. **Battery:** 33 °C throughout, on USB. **App:** 1.2.0 while it was being built.
**How:** the app logs each run; read them with `adb logcat -s flutter | grep GemmaService`. The speed test is the button on the Engine screen.

## Speculative decoding: left off

Speed test, 5 runs each. Greedy, so each setting wrote the same text every time (101 tokens off, 119 on).

| Setting | tok/s, each run | Median | First word, median |
|---|---|---|---|
| Off | 17.3, 17.9, 17.7, 18.2, 18.6 | **17.9** | 269 ms |
| On | 13.9, 16.3, 15.0, 15.3, 16.0 | **15.3** | 411 ms |

On is 15 % slower for plain sentences. For a bin answer (JSON) it made no clear difference: 18.3 tok/s on and 17.7 off, on the second
run after a load (n = 1 each). The rule in the spec was "on only if it is 10 % faster", so the default stays off. The switch is in
Engine → Tune.

## The first answer after a load was slow

The GPU prepares its programs on the first prompt. That wait used to land on the first question:

| | First word |
|---|---|
| Bin answer, first after a load (n = 1) | 4.5 s |
| Bin answer, second after that load (n = 1) | 0.8 s |

So the app now reads one bin question while it starts ("WARMING UP"). The first question after a start, a how-to question, then had
its first word in **0.9 s** (n = 1). The price: the model is ready after 9.9 s (n = 1; 5.2 s to load, 4.7 s to warm up) and not after 4 to 5 s. A
question typed before that waits for it. Someone who types at once therefore waits about as long as before; anyone else waits
seconds less.

## What a question costs

One run each, after the warm-up unless noted.

| Question | Tokens read | First word | Tokens written | Speed | Whole answer |
|---|---|---|---|---|---|
| "old AA battery" (bin shown after 2.3 s) | 964 | 1.3 s | 135 | 14.4 tok/s | 10.6 s |
| "How do I start composting?" | 441 | 0.9 s | 80 | 16.0 tok/s | 5.8 s |
| "hi", typed while the model loaded, before the warm-up existed | 96 | 3.3 s | 23 | 11.7 tok/s | 4.7 s |

Writing takes most of the time, so shorter answers help more than shorter prompts.

## Not measured

Accuracy on the phone, a hot phone, other phones, the CPU setting, and context 4096.
