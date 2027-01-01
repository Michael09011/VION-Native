# VION Native 기능 동등성 전수 점검 / Feature parity audit

**기준일:** 2027-01-02 KST · **비교 기준:** Python VION [`c70015833dc76428a7c0163db49b6ab66786c94b`](https://github.com/Michael09011/VION/tree/c70015833dc76428a7c0163db49b6ab66786c94b) (README의 정식 0.3.2) 및 Swift VION Native [`v1.0.0 / 0f3bbd1202a9dbf49ce7e381efb236dc74a3d6c3`](https://github.com/Michael09011/VION-Native/tree/v1.0.0). 2027-01-01 부여된 초기 Native 개발 요구와 2027-01-02 1.0.1 보완 요구를 함께 비교했다. 두 저장소를 별도 경로에 읽기 전용으로 클론해 소스·README·CHANGELOG·설정 및 스키마를 검토하였다. 개인 라이브러리·방송 URL·토큰을 읽거나 전송하지 않았고 이 점검 자체에서는 빌드/테스트/설치/릴리즈하지 않았다.

**중요:** 아래 표는 고정된 **1.0.0 기준선**이다. 1.0.1 개발 중 변경은 통합 후 해당 커밋과 실제 테스트를 근거로 별도 열/보고서에 기록해야 한다. 이 표의 개선 항목은 **계획/필요한 검증**이지 완료된 구현이 아니다. Python 0.3.2 검증 결과 역시 Python 릴리즈의 증거이며 Swift의 증거가 아니다.

## 판정 기준

- **완료 (I)**: Native 1.0.0에서 실제 호출 경로가 존재하는 소스 기능. 자동/실기기 검증 별도 표기.
- **부분 (P)**: 코어 또는 UI 일부가 연결되어 있으나 전체 요구 미충족.
- **미구현 (M)**: 코어 및 UI 모두에서 제공되지 않거나 기능적 호출 경로가 없음.
- **퇴보 (R)**: Python에 실제 구현된 기능이 Native에서 없어졌거나 손실/축소됨.
- **대체 (N)**: 네이티브 기술로 의미상 대체. 완전한 동등성은 별도 검증.
- **실기기 (D)**: 실제 Mac/모델/미디어/네트워크 검증 필요. 코드 및 단위 테스트만으로 완료 판정 불가.
- **해당 없음 (—)**: Python 자체가 지원하지 않았거나 새로운 Native 요구. 여기에 M/P가 병기되면 신규 목표.

소스 경로 약어: Python **P** = 원본 VION의 `src/vion/`; Native **S** = `Packages/VIONCore/Sources/`, **E** = `Packages/VIONEPGKit/Sources/`, **V** = `Packages/VIONMacPlayback/Sources/`, **C** = `Packages/VIONCaptionKit/Sources/`, **B** = `Packages/VIONMPVBridge/`, **D** = `Packages/VIONDesignSystem/Sources/Design.swift`, **A** = `Apps/macOS/VIONApp.swift`, **H** = `Packages/VIONPlayerKit/Sources/PlaybackHealth.swift`. 함수/타입 이름은 기준 커밋에서 검색 가능하다.

## 1. 플레이리스트 / 채널

| 기능 | Python 0.3.2 근거 | Native 1.0.0 근거 | 판정 | 1.0.1 수용 기준 |
|---|---|---|---|---|
| 로컬·URL M3U/M3U8/JSON 등록 | `P/library.py:fetch_playlist`, `P/playlist.py:decode_playlist`, `P/source_ui.py:PlaylistPage` | `S/PlaylistParser.swift:parse`, `A:importURL/importFile` | I | 유효/불량/압축/로컬/HTTP 테스트 |
| JSON VidLync categories/nested/aliases/metadata-only, 상대 URL | `P/playlist.py:_json_channels` | `S/PlaylistParser.swift:parseJSON`; ID를 다시 생성하므로 원본 provider ID 미보존 | P/R | 원본 식별자 분리; 중첩/quality/URL 회귀 |
| M3U 확장 태그·HLS 직접 식별 | `P/playlist.py:_m3u_channels` | `S/PlaylistParser.swift:parseM3U` | I | HLS 자체를 채널 목록으로 오인하지 않음 |
| GZIP 및 크기 제한 | `P/playlist.py:MAX_PLAYLIST/decode_playlist`, `read_limited` | `S/BoundedData.swift:unpack/read`, `PlaylistParser.limit` | I/N | 32 MiB/손상/폭탄 거부 |
| 개별 스트림 등록 | `P/source_ui.py:PlaylistPage` | `S/PlaylistParser.swift:direct`, `A:importURL(direct:)` | I | 실제 direct URL 및 오류 처리 |
| 등록 URL/로컬 경로 변경 | `P/source_ui.py:edit/save/pick_file`, `P/desktop.py:submit_source` | `A` rename/remove만; 재등록 우회 | R | 같은 source ID, 새 URL 유효 후 원자적 교체; 로컬 재지정 |
| 개별 수동 갱신 | `P/desktop.py:refresh_source/submit_source`, `P/library.py:save` | `S/Models.swift:replacePlaylist`는 코어만; `A` 호출 없음 | R | 원본 재읽기, UI 경로, 실패시 이전 유지 |
| 전체 수동 갱신 | Python 개별 관리; 전체 일괄 호출은 확인 안 됨 | 없음 | M | 유효 등록 소스 순차 또는 제한된 동시성; 직접 URL 제외 |
| 자동·앱 실행 시 플레이리스트 갱신, 주기 설정 | Python은 EPG 자동 갱신, 플레이리스트 주기는 확인 안 됨 | 없음 | M | 기본 비활성/명시 opt-in, due/launch/interval, 상태 지속 |
| 진행·마지막 갱신 시각·결과/건수/오류 | `P/library.py:Source, updated,error,skipped` 및 SourceTask | `A:working`은 최초 import; `Playlist.inspected/skipped`만 | P/R | per-source in-flight/success/failure, no auth URL |
| 기존 목록 유지·중복 실행 차단 | `P/desktop.py:pending_sources/submit_source`, `P/library.py:save/source_error` | 최초 추가만 `working` 플래그; 실패하면 이전 기존 목록은 남음 | P/R | 한 소스 중복 요청 금지, 원자적 저장/실패 복구 |
| 동일 소스 중복 처리 | `P/library.py:save` 동일 kind/location 재사용 | `A:add` 무조건 append, UUID 부여 | R | 동일 등록 주소/편집 충돌 처리; 주소를 로그에 쓰지 않음 |
| provider ID/TVG/URL 고유 채널 매칭, 신규·변경·삭제 | `P/library.py:save` provider_key 및 고유 TVG로 ID 갱신 | `S/PlaylistParser.swift:parse` UUID+index 생성; `Models.swift:replacePlaylist` ID/TVG 일부(미연결) | P/R | 고유 우선 매칭, 중복/충돌 분리, 이전 ID 보존·변경 통계 |
| 삭제 채널의 즐겨찾기·최근 시청·재생설정 보존 | `P/library.py:save` active=0; 즐겨찾기/시청/재생설정 있는 행 유지; 기타 정리 | Native 채널 active 필드 없음; replace는 제거 후 데이터 소실 | R | 원본에서 사라진 채널은 숨기거나 inactive로 보존, 재등장 회복; 사용자 삭제와 구분 |
| 플레이리스트 순서·목록 즐겨찾기 | `P/library.py:move/toggle_playlist_favorite`, `P/desktop.py:playlist_menu/favorite_playlist`, `P/source_ui.py:move` | 배열 순서는 유지하나 이동·즐겨찾기 조작 없음 | R | 순서/목록 즐겨찾기 UI+지속 |
| 통합/목록별 스코프·검색/국가·카테고리 | `P/desktop.py:scope/select_source/filter` | `S/Models.swift:filtered`, `A:sidebar/rightPanel` | I | 통합/목록별/검색 복합; 탐색 중 재생 유지 |
| 즐겨찾기 등록/해제·최근 기록 | `P/library.py:toggle_favorite/watched` | `S/Models.swift:favorite/watched`, `A:favorite/onPlaying` | I | 새로고침/앱 재시작 후 유지 |
| 통합 즐겨찾기 순서 조절 및 소스 이름 표시 | `P/library.py:move_favorite`, `P/desktop.py:move_favorite/channel_menu` | bool favorite만; UI card에 원본 이름과 정렬 조작 없음 | R | 순서 저장, 원본 소스 라벨, 양쪽 UI에서 접근 |
| 수동 채널명 | Python 자체도 개별 채널명 편집 확인 안 됨 | 없음 | M | provider 명과 사용자 명 분리, refresh 후 유지/reset |
| 소스별 HTTP 요청 기본헤더/format pin | `P/source_ui.py:edit/save`; `P/desktop.py:SourceTask`, `P/library.py:sources.headers/expected` | 파서 안전헤더 지원; `A` Channel Headers만; 소스 기본헤더 및 고정 형식 없음 | R | source defaults+entry override+manual, 요청마다 격리, expected 유지 |
| 개별 HTTP User-Agent/Referer/Origin 및 수정 | `P/playlist.py:headers/stream_options`, `P/mpv.py:load` | `S/PlaylistParser.swift:safeHeaders`, `A:saveHeaders`, `B/Bridge.c` | I/P | 테스트로 실제 전달 확인; 사용자 override와 provider 헤더 분리해 갱신 보존 및 reset |
| 조건부 로고·메타데이터 | `P/desktop.py:request_logos`, `P/logos.py` opt-in 제한 512 kB·해상도/캐시 | `A:Logo` AsyncImage 자동 요청 및 fallback; 민감 URL 차단; 전용 제한/옵션/캐시 관리 없음 | N/P/R | 기본 opt-in/명시적 요청, 크기 제한/TTL, 캐시 상태/삭제, 민감 URL 제외 |
| 프로그램까지 검색 | Python 검색은 채널 필드+현재 방송 라벨 `P/desktop.py:channel_search_text` | `A:검색`, `S/Models.swift:filtered` 채널 필드 중심 | P/R | 프로그램 제목 검색 또는 UI에서 검색 범위 정확히 알림 |

## 2. EPG

| 기능 | Python 근거 | Native 근거 | 판정 | 1.0.1 수용 기준 |
|---|---|---|---|---|
| XMLTV/XMLTV.GZ 파일/URL | `P/epg.py:parse_xmltv/Guide.save`, `P/guide_ui.py:edit_sources` | `E/XMLTV.swift:parse`, `A:importFile/importURL` | I | 제한된 XML/gzip, 다운로드 실패 유지 |
| DTD/entity/크기·정합 검사 | `P/epg.py:parse_xmltv` | `E/XMLTV.swift:parse/Reader` DTD·entity 차단, 입력/출력·채널·프로그램 상한 | I | 악성 입력 및 압축폭탄 테스트 |
| EPG 소스 등록·수정·삭제, 주소 지속 | `P/epg.py:Guide.sources/save/remove`, `P/guide_ui.py:edit_sources` | 단일 `guide.json`만 저장; URL/파일 원본·관리 UI 없음 | R | 독립 source ID/URL/path/name, 편집 검증, 삭제 확인 |
| 복수 EPG와 소스 우선순위 | `P/epg.py:epg_source(priority)`, `resolve_channel` | `E/Guide` 단일 집합, 새 import가 기존 guide 교체 | R | source 별 namespace 및 우선순위; 충돌 분리 |
| 수동 갱신·CH/방송수 통계 | `P/guide_ui.py:refresh/display`, `P/epg.py:source_stats` | 프로그램 총수만; 다시 import 필요 | R | source별 refresh, 결과/카운트 |
| 자동 갱신·시작 시 확인 | `P/desktop.py:refresh_due_guides`; 설정 opt-in, 1h check, 12h due, 시작 후 check | 없음 | R | 설정/interval, source 갱신 실패 backoff, 재중복 방지 |
| 채널 자동 매핑 EPG/TVG/이름/별칭 | `P/epg.py:match/resolve_channel` 명시 ID 우선, 애매하면 거부 | `E/Guide.resolve` 명시 ID·정규화 이름/별칭, ambiguous 회피 | I/P | 복수 소스에서도 강한 ID 우선; 약한 이름 매칭 충돌 방지 |
| 채널 수동 매핑·지속 | `P/epg.py:set_mapping`, `P/guide_ui.py:mapping` 전체 행에서 가능 | `A:guideView` 현재 재생 채널에서만 Picker; guide 저장 | P/R | 선택한 모든 채널, 소스+station; reset 명확히 |
| 현재/다음 방송 및 진행률 | `P/desktop.py:update_programme`, 60s 갱신 | `E:Guide.current/schedule`, `A:home/rightPanel` 현재+24h 프로그램 리스트; 전용 다음 표시/주기 tick 없음 | P/R | now/next 자동 갱신, 진행률 실제 시각 |
| 날짜별 멀티채널 시간축·프로그램 상세·클릭 재생 | `P/timeline.py:Timeline` 및 `P/guide_ui.py:display/details/select` | `A:guideView/schedule` 단일 재생 채널 24h 리스트; 다채널 timeline 없음 | R | 날짜 이동, 시간축 헤더, 선택/재생/한 화면 성능 |
| 매핑 진단 및 소스 통계 | `P/epg.py:timeline/resolve_channel`, `P/guide_ui.py` | 현 source/program count만 | R | 어떤 매핑/실패인지 개인정보 없이 표시 |
| 시간대·수동 오프셋 | `P/epg.py:timestamp` timezone; 수동 오프셋 확인 안 됨 | `E/XMLTV.swift:timestamp` 명시 timezone/UTC default; 오프셋 없음 | I/M | UTC·JST/KST, offset 테스트, DST/경계 |
| 데이터 캐시·만료 정리·부분 실패 | `P/epg.py:Guide.save` source별 트랜잭션; stale program 선택삭제는 확인 안 됨 | `A:saveGuide` atomic single JSON; 실패 import 기존 유지; 만료/자동 정리 없음 | P/R | source cache 별 원자적 교체, 실패 source 보존, 만료 한도 |
| 공개 preset | `P/guide_ui.py:add_japan` 명시 opt-in 검증 preset | 없음 | R | preset 재도입 시 링크 접근/출처 확인 및 무료 opt-in; 임의 방송 주소 번들 금지 |

## 3. 영상/오디오·플레이어 및 복구

| 기능 | Python 근거 | Native 근거 | 판정 | 1.0.1 수용 기준 |
|---|---|---|---|---|
| libmpv OpenGL·VideoToolbox | `P/mpv.py:Engine`, `P/player.py:Video` | `B/Bridge.c`, `V/MPVEngine.swift:VideoSurface` | N/I/D | libmpv 유지, HW/SW 실제 출력·오디오, no AVPlayer |
| 자동/하드웨어 전용/소프트웨어 전용 선택 | `P/mpv.py:switch_decoder`, `P/desktop.py:set_decoder` | `S/Models.swift:DecoderMode`, `V:setDecoder`: hwdec-software-fallback 및 hwdec | I/D | 실제 VideoToolbox 오류 fallback, HW only는 허용 안 됨, 실제 tag |
| 현재 방송 HW/SW 배지 즉시 전환 | `P/desktop.py:toggle_decoder/update_badges` | 설정 Picker 및 진단, 재생바 배지 전환 없음 | R | 현재 채널만 즉시 적용 및 다음 채널 기본 모드 |
| 화면 비율 Original/16:9/4:3 | `P/desktop.py:playback_menu/set_channel_playback` | 없음 | R | 실제 libmpv property set/readback + 저장 |
| 영상 확대/맞춤/채우기/Stretch | Python 기존 Original/ratio; zoom 별도 확인 안 됨 | 없음 | M | 서로 다른 샘플 성능/비율, 실제 속성 적용 |
| 오디오·비디오·자막 트랙 자동/off/선택 | `P/desktop.py:fill_tracks`; vid/aid/sid | 없음 | R | 실제 track-list API, 없음/자동/off/트랙 선택 |
| 채널별 영상 비율·트랙 기억 | `P/library.py:playback/set_playback` | Channel 모델 재생 설정 없음 | R | 재생/갱신/앱 재시작 유지, stale 트랙 안전 fallback |
| 외부 자막 파일·오디오/자막 싱크·디인터레이싱 | 기존 Python menu는 내장 track만 확인 | 없음 | M | 로컬 파일 선택, audio-delay/sub-delay/deinterlace 적용과 reset |
| 채널 이전/다음 (현재 재생 소스 범위) | `P/desktop.py:step` | `A:controls` ±10초 seek; 채널 클릭만 | R | 현재 방송에서 채널 전환 UI/키보드, source 스코프 유지 |
| 재생/일시정지/정지·시크 | `P/desktop.py:pause/stop` | `V:togglePause/stop/seek` 및 pause/seek UI, stop UI 없음 | P/R | Windows/파이썬 영향 없이 stop UI, live seek 가능 범위 |
| 볼륨/음소거 | `P/desktop.py:volume` 및 mute control | `V:setVolume` slider, 지속 `Library.volume`; mute 없음 | P/R | volume last + audible mute toggle, 저장 |
| 전체 화면/ESC·hover hide | `P/desktop.py:enter_fullscreen_layout/restore_window_layout/hide_controls` 커서도 숨김 | `A:togglePlayerFullscreen`, live render surface, 3s controls, Esc | N/I/P/D | 물리 fullscreen 반복, 커서 hide/복귀, 같은 엔진 |
| 키보드/미니플레이어/always on top | `P/desktop.py:mini_player/toggle_top/eventFilter` | 전체화면 Esc/double tap 외 구현 없음 | R | 주요 키 조작/작은 창/위에 유지 및 복원; 단축키 실제 동작 |
| 영상 코덱/해상도/FPS/bitrate/decoder | `P/desktop.py:inspect/diagnostics` | `V:poll`, `H:PlaybackDiagnostics`, `A:diagnostics` | I/P/D | 수치 실제 property read; 오디오 bitrate/cache/drop count 등 추가 |
| 엔진/FFmpeg capability, diagnostics copy/export | `P/mpv.py:ffmpeg_capabilities`, `P/desktop.py:diagnostics/export_diagnostics` | 진단 카드만; API capability/복사·텍스트 저장 없음 | R | 실제 버전/코덱/프로토콜 조회, redacted copy/export |
| MPEG-TS/HLS/DASH/RTSP/RTMP/FLV/MKV/MP4/SRT 등 | `P/playlist.py:STREAM_SCHEMES`; Python docs/playback-0.3.0.md 검증 범위 제한 | `S/PlaylistParser.swift:schemes`; 패키지 libmpv+FFmpeg; 프로토콜별 테스트 미수행 | P/D | 실제 합성/허가된 fixture 매트릭스, 미지원 표시. DRM 우회 없음 |
| 재생 중 화면 이동 시 중단 없음 | `P/desktop.py:select_source` UI와 현재 스트림 분리 | `A:content` ZStack 지속 renderer, play path | N/I/D | setting/home/fullscreen 반복 실기기; 채널 전환 계속 |
| 스트림 frame stall 감지 | `P/playback_health.py:FrameWatch` + `P/desktop.py:inspect` 연결 | `H:FrameWatch` 코어 있지만 `V:poll/draw` 연동 없음 | R | video frame/clock 전진 기반; paused/buffer/audio-only 제외, 실제 정체 복구 |
| 오류별 HTTP·timeout 복구/지수 백오프 | `P/playback_health.py:retry_delay/retry_after_seconds` + `P/desktop.py:display_state/reconnect` | `H:RetryPolicy` 최대 3; `V:poll` HTTP 코드 있는 error만 호출; 429 제외, status 없는 timeout 미처리 | P/R | transient vs permanent/auth/429; max/state/cancel; 설정, timeout |
| 429 Retry-After | Python 코드 파싱 및 대기, 실제 서버 429 미검증 | `H:retryAfter` 있음; 429는 자동 재접속 안 함 | P/R | Retry-After 안전 반영; 없는 경우 제한; 무시하지 않음 |
| 네트워크 단절·복구·절전/복귀 | Python timer 복구; OS path/sleep 별도 확인 안 됨 | path monitor/sleep 대응 없음 | M/P | network/sleep lifecycle에 따른 단일 재생/재시도, 사용자 중지 존중 |
| 수동 재연결 | `P/desktop.py:reconnect` | 채널 재클릭으로 우회; 전용 버튼 없음 | P/R | 명시 manual reconnect, old session cancel |
| 재연결 중 뒤늦은 이벤트 및 중복 세션 차단 | `P/desktop.py:cancel_reconnect/start` | `V:generation/retry?.cancel`; 이벤트는 현 channel에 연결, 전체 race 미검증 | P/D | 채널 churn/stop 중 pending retries, stale loaded events, 한 엔진 |
| 실패 안내·상태 및 URL/token 마스킹 | `P/desktop.py:error_text/display_state` + 안전 메시지/backup redaction | `V:failure` 일부 고정문구, 앱 다수 영어; raw header 값 표시·내보내기 없음 | P/D | 인증 URL/토큰 포함 금지, 사용자 오류 타입별 안내, 실제 logs 검사 |
| 종료/잔류 프로세스·스레드 | `P/desktop.py:closeEvent`, `P/mpv.py:close` | `V:shutdown` 정의, `VideoSurface.dispose` 릴리즈는 있음; 명시 앱 종료 훅 통한 engine/captions shutdown 검증 미확인 | P/D | 종료 시 task/timer/tap/renderer/engine 정리 및 잔류 확인 |

## 4. Apple 온디바이스 자막·번역 (Python에 없는 Native 신규 기능)

| 기능 | Native 1.0.0 근거 | 판정 | 1.0.1 수용 기준 |
|---|---|---|---|
| 재생 PCM 추출 | `C/AppleCaption.swift:OwnProcessTap` CoreAudio process tap, AVAudioPCMBuffer; libmpv PCM API 직접 아님 | N/I/D | VION process만, microphone/다른 앱/클라우드 없음; 방송·권한 실기기 |
| SpeechAnalyzer/SpeechTranscriber ko/ja/en | `C:AppleCaptionController.start/availableLocales/installedLocales/installSpeech`; 실제 M1 일본어 사용 확인 | I/D | 실제 세 언어 모델/지원 여부 및 다운로드/거절 처리 |
| TranslationSession installed-only, 원문+번역 | `C:AppleCaptionTranslator`, `CaptionPresentation`, `A:live`; 실제 ja→ko 사용자 확인 | I/D | ko/ja/en 조합·설치/미설치 상태, 이전 번역 연결 |
| Foundation Models 문맥/요약 | `C:AppleContextRefiner.refine/summarize`, `A:settings` | P/I/D | 선택 기능, 모델 미지원이면 인식/번역 정상 유지; 실제 모델 및 요약 검증 |
| 그룹/즉시 모드, 지연 제한 | `C/Caption.swift:CaptionGrouping/CaptionPipeline`, `docs/swift-native/CAPTION-GROUPING-EXPERIMENT.md` | I/D | 합성/실제 자막 latency, bounded queue, 긴 세션 과부하 |
| 언어 선택/모델 준비 | `A:settings/prepareTranslationModel`, `C:runtimeState/translationState` | I/P/D | 시스템 다운로드 안내·지원/준비/실패 실제; 선택 지속 여부 |
| 글꼴·크기 | `A:live` 시스템 font, `fontSize` slider | P | 폰트 선택·크기·접근성/레이아웃 및 저장 |
| 원문/번역 글자색·배경색·투명도 | `A:live` white/cyan/black 고정, opacity slider | P | 각 색·background opacity, 명암/글자 가독성 |
| 자막 위치 및 표시 시간/싱크 | `A:live` bottom 정렬, `CaptionPresentation` 12s age 기준; 위치/시간/오프셋 조정 없음 | P/M | top/bottom·safe margin, 기간·signed delay, export timestamps |
| 원문/번역/동시 표시 옵션 | `A:live` 동시 표시, 새 draft도 표시; 별도 모드 없음 | P | 3가지 모드 동작 및 실패 시 원문 정책 노출 |
| 채널 전환 취소·비활성화 리소스 해제 | `A:play/toggleCaptions/startCaptions`, `C:stop/generation` | I/D | 연속 채널 전환·off/on, old cue 및 작업 제거, 실제 종료 |
| 자막 기록·TXT/SRT/VTT export | `C:CaptionExport`, `A:export` | I/P | 실제 export 읽기 검증, bounded history, 사용자 파일 외 전송 금지 |
| ScreenCaptureKit fallback | 초기 후보 검토; 실제 OwnProcessTap 대체 사용 | N/M | 공식 API 대체 구현의 필요성 평가; DRM/권한 우회 금지 |

## 5. 데이터/설정·마이그레이션

### 원본 스키마 → Native 데이터 매핑

| 원본 Python SQLite/QSettings | Native 1.0.0 대응 | 1.0.0 판정 / 손실 방지 요구 |
|---|---|---|
| `sources` id,name,kind,location,format,expected,headers,updated,error,position,skipped,favorite | `Playlist`: id,name,kind,location,format,channels,inspected | P/R: id prefix 변환, 순서 by position, 예상 형식/소스 헤더/시간/오류/목록 favorite 미이관 |
| `channels` id,source,provider_key,content,active,favorite(order),watched,playback | `Channel` id,name,url,logo,category,country,description,streamType,epgID,tvgID,isLive,featured,headers,aliases,favorite(bool),watched,needsCredentials | P/R: id prefix, 이름/URL/헤더·메타데이터 이관, provider_key/active/favorite 순위/playback 누락. Inactive 좋아요/시청행은 그대로 들어가 active 구분 없음. |
| `epg_source` id,name,location,remote,priority,updated | 단일 `Guide`에는 source 목록 없음 | R: source 등록속성 및 우선순위/갱신 시각 누락 |
| `epg_label` source,station,label / `epg_programme` source,station,start,stop,title,description / `epg_mapping` channel,source,station | `LegacySnapshot.guideRows/labels/mappings`; `Guide(legacy:)` station namespace source:station | N/P: 데이터/명시 매핑 이관, 자동 source priority/등록 재구성 없음. 1.0.0 guide 파일 호환성을 유지하며 신규 source namespace로 이관할 것. |
| `preferences` language,theme,decoder,auto_epg,logos,reconnect,volume,rail_compact,channel_panel,channel_width,geometry,last_channel,selected_playlist,updates/automatic,updates/previews,backup/automatic | `Library` language,volume,reconnect,decoder; groupedTranslation는 별도 UserDefaults | P/R: LegacyImport는 네 키만 이관. theme, EPG, logo, UI geometry, update, backup, 선택 상태 누락. Qt geometry는 네이티브 레이아웃에 정확히 호환되지 않으므로 안전 대체. |
| `profile_meta` version/preferences-imported | schema version 마커 없음; 이전 profile 존재 여부/JSON decode, importLegacy는 빈 목록 요구 | P/R: 명시 schema/version-upgrade/transaction/rollback 미구현. |
| 이전 경로 탐색 및 WAL 읽기 | `P/userdata.py:legacy_profiles/open_profile` | `S/Legacy.swift:LegacyImport.read`, `Packages/VIONLegacySQLite/Legacy.c` SQLITE_OPEN_READONLY/BEGIN; `A:importLegacy` 한 경로 | N/P: 원본 쓰기 방지 좋음, 경로 탐색·이관 설정 완전성 부족. |

### 데이터 기능

| 기능 | Python 근거 | Native 근거 | 판정 | 1.0.1 수용 기준 |
|---|---|---|---|---|
| 프로필 지속 및 1.0.0 호환 | `P/userdata.py:open_profile`, `P/library.py` SQLite | `S/Profile.swift:LocalProfileStore` owner-only JSON atomic; `A:saveGuide` 별도 JSON | N/I/D | 기존 필드 누락에도 decode default, migration test, raw byte rollback backup |
| Python 원본 보존·마이그레이션 | `P/userdata.py:open_profile/legacy_profiles` read-only backup + migration | `S/Legacy.swift` read-only C bridge; `A:importLegacy` 빈 Native 상태에서만 | N/P/D | 필드 mapping 표, source/EPG/preferences/ID 보존, 기존 Native 사용자 데이터 미덮어쓰기 |
| 앱 버전 변경/데이터 이관/목록 삭제 전 자동 백업·5개 보존 | `P/backup.py:automatic_backup/remove_playlist`, `P/userdata.py:open_profile` | profile 원본 파일 보존/atomic write, 자동 스냅샷 없음 | R | 백업 전후 hash, 자동 불필요 원본 삭제 금지, 정책·옵션 |
| 설정/전체 데이터 export/import | `P/backup.py:export_backup/read_backup/restore` `.vionbackup` | 없음 | R | 검증된 파일 format/version, no secret default, 실패 기존 유지 |
| 플레이리스트 내보내기·가져오기 `.vionplaylist` | `P/backup.py:export_backup`, `P/desktop.py:export_data/restore_data` | M3U/JSON import, 자체 backup/playlist 포맷 없음 | R | legacy format 호환 여부 명시, source별 내보내기 및 검증된 import |
| 병합/전체 교체·기존 우선 | `P/backup.py:merge_sources/merge_channels/restore`; 전체 교체 전 backup | 없음 | R | 중복 충돌·기존 데이터 우선, 사용자가 명시 확인 시에만 교체 |
| URL/token/헤더 보호 | `P/backup.py:endpoint/clean_channel/clean_preferences` 공유 backup에서 인증 제거 | `S/Profile.swift:CredentialPolicy`, 사용중인 `LocalProfileStore` 0600 plaintext; 이전 Keychain profile 제거하지 않음 | N/P | 외부 export 기본 redaction, 로컬 owner-only 백업 분리. Keychain 반복 팝업 제거 결정 유지. |
| 데이터 경로/백업 폴더 표시·열기 | `P/desktop.py:preferences/open_data_folder` | 설정에 importLegacy 버튼만; 위치 표시/열기 없음 | R | NSWorkspace/Finder open 지정 로컬 경로 |
| 캐시 사용량/선택 삭제 | `P/logos.py` bounded logo cache, cache manager 확인 안 됨 | `A:AsyncImage` 전용 cache 관리 없음 | P/M | 앱 자체 소유 cache만 계산/선택 삭제, source/profile/signing key 삭제 금지 |
| 앱 초기화·사용자 확인 | Python 별도 초기화 확인 안 됨 | 없음 | M | 데이터 보존 백업 + explicit confirmation; 되돌리기/실패 롤백 |

## 6. UI/언어/환경 및 버전 관리

| 기능 | Python 근거 | Native 근거 | 판정 | 1.0.1 수용 기준 |
|---|---|---|---|---|
| SwiftUI/AppKit ARM64 전용/기존 Python·Windows 보존 | Python PySide6 UI, 기존 분리 유지 | `A:VIONApp`, `Package.swift`, `B`, 독립 bundle ID, macOS 26+ source/27.2 검증 | N/I/D | CLT build, M1 8GB, 원본 Python repo untouched, Intel 또는 26.x 성공 추정 금지 |
| 다크/라이트/시스템 테마 | `P/appearance.py:apply_palette`, `P/desktop.py:preferences` | `A` preferredColorScheme(.dark), `D` 고정 색 | R/D | dark/light/system 색 대비, 시스템 반영 및 UI 실기기 |
| 한국어/영어/일본어 설정 및 즉시 전환 | `P/i18n.py`, `P/desktop.py:apply_language` 및 Qt 번역 | `D:L10n`, `A:settings` 언어 Picker | I/P | 신규/기존 모든 사용자 노출 문자열 언어 전수, technical codec 원문 허용 |
| 시스템 언어 자동 감지 | Python 기본 en 설정 | Native `Library.language` ko 기본, 시스템 자동 옵션 없음 | M | ko/en/ja 선택 + system Locale fallback |
| 세 언어 알림/오류/설정/메뉴/label 완전성 | Python 일부 영어 지원문구 남음 | Native 숫자·기술 필드 외 Language/Decoder/Reconnect, speech/profile/url/save errors 등 영문 하드코딩 | P | 정적 검사 및 각 언어 UI smoke, dynamic placeholders |
| 창 크기/사이드바/채널패널 | `P/desktop.py:sync_rail/toggle_browser/resizeEvent`, adjustable splitter, 560×340 최소 | `A` 좌우 on/off, 고정 min 980×650; adaptive cards | N/P/R/D | 창 크기 변경·좁은 가독성, 수동 패널 너비/compact, 원본 창 상태 저장 |
| 홈/실시간/채널/즐겨찾기/최근 UI | `P/desktop.py` navigation/brand/metadata | `A:home/sidebar/rightPanel` native dashboard, 현재 방송/EPG/로고 | N/I | 가짜 채널/통계 없음, empty states, 실제 데이터 |
| 로딩/에러·빈 목록 상태 | `P/desktop.py:display_state/error_text` | `A:working/live/empty` 일부, source/refresh 상태 없음 | P | 각 data/fetch/retry 상태 명확 표시, 오래된 데이터 유지 |
| 자동 검사·About·버전·릴리즈 노트 | `P/about.py:Updates/AboutDialog/AboutMenu`, `P/releases.py` stable/previews schedule/cache/rate limits | sidebar 1.0.0 정적 표시; in-app updater/About 없음 | R | 사용자 동의·공식 GitHub만, free check, opt-out, offline/limit 안전 |
| DMG 다운로드·SHA256·설치 rollback | `P/releases.py:download_release`, `P/installer.py`, `P/about.py:install_update` | 새 릴리즈 외부 GitHub 다운로드; 앱내 설치 없음 | R | 보안 검증된 다운로드, 인증정보 없음, 서명/해시, 사용자 승인·이전 앱 보존; defer 시 문서에 미구현 |
| 라이선스/오픈소스 고지 | Python LICENSING/THIRD_PARTY_NOTICES 및 About licenses | Native LICENSING/THIRD_PARTY_NOTICES / docs/third-party/vo-MIT.txt / bundling provenance | I/P | UI 내 license/소스 링크 여부, 릴리즈 대응 소스와 버전 일치, Apple 공증 여부 명시 |
| 앱 계정/광고/구독/유료 외부 AI | 원본 자체 외부 광고/계정 없음; 업데이트/사용자 URL 명시 네트워크 | Native 소스 자체 local Apple inference, 사용자가 입력한 source, optional logo network; 외부 AI 없음 | I | CI/클라우드 과금 금지, 광고 없음, private data 및 telemetry 차단 |
| 성능 측정/로그/장시간 과부하 | Python PROGRESS/docs playback fixture·일부 실제 1–3분, 장시간 soak 미검증 | Native STATUS 시작 RSS sample/실제 일본어→한국어 확인; full soak/CPU/mem leak/net interruption 미검증 | P/D | 1.0.1 actual instrument logs + 허용 테스트 소스, 장시간·일 반복, no fabricated claims |

## 7. 1.0.1 릴리즈 게이트 및 실기기 검증 범위

1. **기능 회귀 자동 테스트**: Python README/CHANGELOG에서 확인한 초기명세 외 추가 기능(플리/즐겨찾기 순서, 미니플레이어, per-channel track persistence, 데이터 백업 format, 앱 업데이트/diagnostics 등)도 omission으로 관리한다. 각 주요 기능별 baseline/1.0.1 구현/테스트 파일/실행 결과를 연결한다. 보완하지 못한 기능은 P/R/M에 남긴다.
2. **데이터**: 1.0.0 JSON fixture 및 원본 Python schema synthetic SQLite fixture를 별도 임시 프로필에서 이관. old bytes/hash 그대로, 새로운 optional 필드 decode, backup/rollback 장애 주입, deleted/inactive channel favorites/history mapping recovery, URL rotate/duplicate, EPG source namespace 및 failed source retention 확인. 실제 개인 프로필/stream을 자동 수집하지 않는다.
3. **재생**: Mac ARM64 Release를 실제 설치하고 동일 libmpv 엔진으로 local synthetic H.264/H.265/HLS/MPEG-TS 및 가능한 다른 프로토콜, decoder fallback, track/ratio/delay props, 화면 전환/fullscreen, pause/mute, reconnect/stall/timeout/429/backoff/절전/복귀. 실제 지원하지 않는 프로토콜이나 DRM은 명확히 구분. 원본 Python 릴리즈의 성과를 재포팅 검증으로 간주하지 않는다.
4. **자막**: 1.0.0 성공한 일본어→한국어 실제 경로를 유지. Synthetic text comparison과 실제 방송 처리량/지연/이전 큐 취소/화면 표시 종료, 모델 미설치/권한 거절, export/summary/off 확인. Apple API 내부 param 지원은 현재 SDK에서 검증. 외부 AI 사용 금지.
5. **리소스**: Mac M1 8GB 실제 RSS·CPU/프레임/재생·자막 상태를 시간과 함께 기록. 장시간 연속재생·반복 채널 변경·대량 refresh 및 EPG, 네트워크 장애/복구, 앱 종료 후 남은 process/tap/timer. measured/untested 분리. Linux core 테스트는 Mac 확인이 아니다.
6. **릴리즈**: 기존 v1.0.0 그대로 유지. 개발 브랜치/commit/소스 상태, 테스트 결과 및 미검증 보고서, Mac SDK/CLT 범위, 서명·notarization 여부, 모든 릴리즈 자산별 SHA-256 및 라이선스/대응소스가 일치하는지 확인. 주요 기능 실패 및 실기기 검증 미완료면 정식 릴리즈 보류한다.

## 8. 참고 검증 자료

- 원본 Python: `README.md`, `CHANGELOG.md`, `PROGRESS.md`, `docs/playback-0.3.0.md`, `docs/update-validation-0.2.2.md`; `tests/test_{library,playlists_021,epg,network,playback_health,backup,releases,installer}.py`; `scripts/smoke-{desktop,playlists,layout,upgrade,runtime-settings,fullscreen,updates}.py`.
- Native 1.0.0: `docs/swift-native/STATUS.md`, `docs/swift-native/BUILD.md`, `docs/swift-native/CAPTION-GROUPING-EXPERIMENT.md`, `docs/swift-native/CAPTION-RESEARCH.md`; `Tests/VIONCoreTests/CoreTests.swift`, `Tests/VIONEPGKitTests/EPGTests.swift`, `Tests/VIONPlayerKitTests/PlaybackTests.swift`, `Tests/VIONCaptionKitTests/CaptionTests.swift`, `scripts/test-mpv-headers.sh`.
- 1.0.0 README/STATUS의 Mac 29/29, 실제 owner-confirmed 일본어 음성/한국어 번역, release assets 검증은 **과거 기준선 증거**만이다. 완전한 실기기·멀티언어·오디오/코덱·장시간·다기기 검증으로 확대 해석하지 않는다.

## 1.0.1 개발 브랜치의 구현 상태 (통합 1차)
별도 개발 브랜치이며 기존 v1.0.0과 main은 유지한다. 아래 상태는 소스 연결 및 Mac 통합 테스트를 기준으로 하며 실제 기기 검증과 별개다.

| 범위 | 1.0.1 개발판 | 검증 / 남은 항목 |
|---|---|---|
| 플레이리스트 | 개별·전체 갱신, URL 수정(정상 응답 후 교체), 앱 시작/주기 자동 설정, 성공·실패·추가·변경·삭제·중복 표시, 원본/사용자 이름 및 헤더, 안정 ID·비활성 채널 복구, 저장 전 백업 | 실제 루프백 HTTP 성공/실패, 로컬 파일, 10,000채널 합성 갱신 통과. 공급자 변경 시 기존 수동 헤더 재승인. 소스별 HTTP 헤더·형식 핀·순서/즐겨찾기 편집은 미구현. |
| EPG | 최대 8개 소스 등록·수정·삭제, 개별/전체 수동 및 백오프 자동 갱신·주기, 독립 원자적 캐시, 시간 오프셋, 수동/자동 매핑, 현재·다음·날짜 타임라인, 만료 컷오프 및 인덱스 | 합성 실제 HTTP·캐시 실패·매핑·인덱스 테스트 통과. 장시간 자동 주기와 실제 대형 EPG 기기 검증 필요. 소스 우선순위·기존 Python 전체 EPG 형식/고급 매핑 진단은 부분. |
| 재생 | 화면 맞춤·비율·채널별 확대, 오디오·내장/외부 자막 트랙, 싱크·디인터레이싱·음소거, 수동 재연결, 지수 백오프/타임아웃·정체 감지·절전/네트워크 대응 | 실제 libmpv C 명령/로컬 합성 다중 트랙 probe 및 코어 테스트. 전체 프로토콜·코덱, 하드웨어 실패 실제 폴백, 절전·실제 네트워크 강제 중단, 전체화면 비율/단축키 실기기 검증 필요. 미니플레이어/항상 위·크기 독립 상태는 미구현. |
| AI 자막 | 기존 Apple 전용 인식·번역·문장형/즉시 모드 유지. 글꼴/크기/글자·배경색/불투명도/위치/표시 시간/표시 모드/싱크 오프셋과 리소스 정리 | 7개 신규 표시·시계·채널 세대 테스트 및 실제 설치 Apple 번역 회귀 통과. 음성 인식의 지연은 예측 불가, 싱크는 audio tap elapsed time 기반. 실제 M1 합성 일본어 음성→한국어 번역 및 채널 전환 시 표시 제거 확인. 장시간 실제 방송 자막/자원 해제 계측은 남음. |
| 데이터·설정 | 기존 Library JSON 호환, 설정 별도 저장, 버전형 로컬 내보내기/가져오기, 검증된 backup/rollback, 확인 기반 초기화 및 앱 전용 캐시 용량·선별 삭제 | 합성 이전/트랜잭션·보안 검증. Python .vionbackup/.vionplaylist 전체 포맷 호환·병합/자동 백업 순환·로고 전용 캐시 생성은 부분/미구현. |
| UI·다국어 | 세 언어 기존/신규 키, 시스템/수동 언어, 적응형 다크/라이트, 상태 안내 | 키 전수 검사에서 누락 없음. 실제 화면 3언어·라이트/다크·접근성 전체 검증 필요. |
| 배포 | ARM64 로컬 테스트 빌드와 검증 절차, 공증 없음; 기존 공개 1.0.0 보존 | Linux 코어·Mac 후보 DMG·GUI·업데이터 검증 완료. 장시간·절전·전체 코덱 검증은 남았으며 사용자가 결과 확인 후 macOS 27.2+ ARM64 한정 정식판 승인. macOS 26 지원 미표기. 공식 GitHub 최신 정식 릴리즈 확인, 옵트인 일일 확인, SHA-256 이중 검증 다운로드/취소 및 검증된 DMG 수동 열기 구현; 자동 설치·프리릴리즈 채널은 미구현/의도적으로 제외. |
