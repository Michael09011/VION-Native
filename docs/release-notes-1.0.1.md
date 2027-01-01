# VION Native 1.0.1 · Watch beyond.

**macOS 27.2+ / Apple Silicon ARM64 required.** This is the first feature-parity maintenance release. macOS 26.x and Intel are not supported by this distributed binary. The application uses an ad-hoc signature, not Developer ID signing or Apple notarization; no Gatekeeper workaround is included. Users can build from source.

## 한국어
- 플레이리스트 URL 수정, 개별·전체 및 자동 갱신, 안정적인 채널 ID와 사용자 헤더/즐겨찾기/최근 시청 보존.
- 복수 XMLTV EPG 소스, 매핑, 시간 보정, 갱신 및 실패 시 캐시 보존.
- libmpv 화면 비율/확대, 오디오·자막 트랙, 싱크, 디인터레이싱, 재연결·정체 감지.
- 온디바이스 자막 글꼴·색상·크기·위치·표시 시간·번역 모드 조절; 설정 내보내기/가져오기, 확인 기반 초기화 및 캐시 관리.
- GitHub 정식판 업데이트 확인, 선택적 일일 확인, 다운로드/취소·용량 및 진행률, API와 체크섬 이중 SHA-256 검증. DMG 직접 설치.
- M1 macOS 27.2: 73/73 자동화 검사, 실제 합성 H.264/HEVC 재생 및 Japanese→Korean Apple 자막, GitHub DMG 검증/취소, 1.0.0 데이터 읽기/왕복 확인. Linux 68개 통과, 1개 Mac 프로필 검사 제외, 실패 0.
- 장시간 방송, 전체 프로토콜/코덱, 실제 절전·복귀 및 강제 하드웨어 폴백, macOS 26.x, 공증은 아직 검증하지 못했어. 기존 Python의 일부 백업 형식/미니플레이어/소스 순서 등 미이식 항목은 기능 비교표 참고.

## English
- Individual/all/automatic playlist refresh, editing source URLs and preserving channel identities, custom headers and history.
- Multiple XMLTV sources, mapping and time offsets, transactional EPG cache retention.
- libmpv aspect/zoom, audio/subtitle tracks, sync, deinterlacing, bounded retry and stall recovery.
- Customizable on-device caption presentation and translation; local settings export/import, confirmed reset and cache controls.
- Optional daily official GitHub release checks, manual verified DMG download, cancellation, dual SHA-256 verification and manual installation.
- M1 Mac: 73/73 automated tests; physical synthetic H.264/HEVC playback, Japanese speech → Korean translation and real update-download/cancellation verified. Linux: 68 passed, 1 Mac-profile test intentionally skipped, 0 failures. Long-duration/physical sleep recovery, all formats/codecs, forced decoder fallback, macOS 26.x and notarization are not verified.

## 日本語
- プレイリストのURL編集、個別・一括・自動更新、チャンネルID・ヘッダー・お気に入り・履歴の保持。
- 複数XMLTVソース、マッピング、時刻補正、更新失敗時のキャッシュ保持。
- libmpv映像比率・ズーム・音声/字幕トラック・同期・インターレース解除・再接続。
- オンデバイス字幕の外観・表示時間・翻訳モード、設定のエクスポート/インポート、キャッシュ管理。
- 正式GitHubリリース確認、任意の毎日確認、ダウンロード進捗・キャンセル、SHA-256検証、手動インストール。
- M1 Mac 73/73、Linux 68成功・Mac専用テスト1件除外。日本語音声→韓国語翻訳と合成H.264/HEVC再生を確認。長時間・スリープ復帰・全コーデック・macOS 26.x・公証は未検証。

## Assets and sources
- VION-Native-1.0.1-arm64.dmg
- VION-Native-1.0.1-native-sources.tar.gz (complete corresponding native dependency materials; see LICENSING.md)
- SHA256SUMS.txt
- The app source is the exact v1.0.1 tag in this GPL-3.0-or-later repository.
- [Parity audit](https://github.com/Michael09011/VION-Native/blob/v1.0.1/docs/FEATURE-PARITY.md) · [Test report](https://github.com/Michael09011/VION-Native/blob/v1.0.1/docs/TEST-REPORT.md) · [Release checklist](https://github.com/Michael09011/VION-Native/blob/v1.0.1/docs/RELEASE-CHECKLIST.md)
