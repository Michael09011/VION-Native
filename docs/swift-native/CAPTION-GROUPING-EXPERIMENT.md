# VION Native 1.0.0-alpha.8 — caption grouping experiment

2027-01-01, M1 MacBook Air, 8 GB, macOS 27.2; Apple Translation models for Japanese and Korean installed. No cloud AI or broadcast transcript was used in the comparison. The test inputs are synthetic.

* Immediate mode is the previous final-fragment behavior.
* Sentence mode groups only adjacent final fragments (gap at most 0.65 s, combined span at most 4.5 s, 140 characters). It flushes when a sufficiently long punctuated sentence arrives, or no more than 1.5 s after the first final fragment, whichever comes first. Unfinalized speech remains visible; translation remains bound to its own original. Channel switches cancel unfinished grouping and translation. The optional Foundation Models refiner remains separate.
* The mode preference lives in local UserDefaults and can be switched during playback; switching restarts only the caption session, clearing its transient history. Existing playlists remain unchanged.

## Actual Apple translation A/B
Three synthetic Japanese sentences, warmed model, first run. Separate fragments translated in sequence versus joined text.

| Source fragments | Immediate output | Grouped output | Translation compute (s) |
| --- | --- | --- | --- |
| 今日は / 天気が / とてもいいですね。 | 오늘은 / 날씨가 / 정말 좋습니다. | 오늘은 날씨가 정말 좋네요. | 1.334 → 0.436 |
| このネックレスには / チェーンが / 付属していません。 | 이 목걸이에 / 체인이 / 첨부되어 있지 않습니다. | 이 목걸이에 체인이 포함되어 있지 않습니다. | 1.199 → 0.642 |
| 明日の朝は / 気温が下がる / 見込みです。 | 내일 아침은 / 기온이 내려간다 / 예상입니다. | 내일 아침에는 기온이 내려갈 전망입니다. | 1.310 → 0.756 |

The times are translation API execution only, not end-to-end caption latency. A second run also returned the same text and faster joined translation on all three samples. Grouping adds up to 1.5 s of intentional waiting; speech recognition finalization and queue time are additional. Real live translation fluidity and long-session resource use need user playback verification.

## Regression
29/29 Mac Swift Testing passed including bounded grouping, timed flush, no loss across a large gap, cancellation on channel switch, real Apple translation, and existing playback/library/EPG tests. No GitHub Actions.
