<div align="center">
  <img src="docs/assets/vion-icon.png" alt="VION Native 앱 아이콘" width="120">
  <h1>VION Native</h1>
  <p><strong>Watch beyond.</strong></p>
  <p>Apple Silicon을 위한 차세대 네이티브 AI IPTV 플레이어</p>

  <a href="https://github.com/Michael09011/VION-Native/releases/latest"><img src="https://img.shields.io/github/v/release/Michael09011/VION-Native?style=for-the-badge&amp;label=Release&amp;color=7955F5" alt="최신 릴리즈"></a>
  <img src="https://img.shields.io/badge/macOS-27.2%2B-141D2B?style=for-the-badge&amp;logo=apple&amp;logoColor=white" alt="macOS 27.2 이상">
  <img src="https://img.shields.io/badge/Apple%20Silicon-ARM64-5268E8?style=for-the-badge" alt="Apple Silicon ARM64">
  <img src="https://img.shields.io/badge/Swift-6-F05138?style=for-the-badge&amp;logo=swift&amp;logoColor=white" alt="Swift 6">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-GPL--3.0--or--later-22C55E?style=for-the-badge" alt="GPL 3.0 이상"></a>

  <p><a href="https://github.com/Michael09011/VION-Native/releases/latest"><strong>정식 버전 다운로드</strong></a> · <a href="#주요-기능">주요 기능</a> · <a href="#빌드-및-검증">빌드 및 검증</a></p>
</div>

---

## 소개

**VION Native**는 macOS 전용으로 설계한 무료 오픈소스 IPTV 플레이어입니다. SwiftUI와 AppKit 기반의 네이티브 인터페이스, libmpv/FFmpeg 재생 엔진, Apple 온디바이스 음성 인식 및 번역을 결합했습니다.

기존 [VION (Python / Windows)](https://github.com/Michael09011/VION)과는 독립적으로 개발되며, 기존 프로젝트의 코드와 Windows 지원은 유지됩니다.

## 주요 기능

| 기능 | 설명 |
| --- | --- |
| 네이티브 UI | 다크·라이트 테마, 반응형 대시보드, 채널 검색·필터, 즐겨찾기·최근 시청, 영상 전용 전체화면 |
| 플레이리스트 | M3U·M3U8·JSON 파일/URL 가져오기, 다중 목록, URL 수정, 개별·전체·자동 갱신, 채널 ID 및 사용자 지정 헤더 유지 |
| EPG | XMLTV, 복수 편성표 소스 관리, 수동·자동 갱신, 자동·수동 매핑, 시간 오프셋, 현재·다음 방송 |
| 재생 엔진 | libmpv·FFmpeg·VideoToolbox, 영상 비율·확대, 오디오·자막 트랙, 싱크·디인터레이싱 조절, 상태 진단 및 재연결 |
| AI 자막 | Apple 온디바이스 음성 인식 및 번역, 원문·번역 동시 표시, 즉시·문장형 모드, 글꼴·색상·크기·위치·표시 시간, TXT·SRT·VTT 내보내기 |
| 앱 업데이트 | 공식 GitHub 정식 릴리즈 조회, 선택적 일일 자동 확인, 직접 다운로드·취소, SHA-256 무결성 검증, DMG 수동 설치 |
| 데이터 관리 | 로컬 설정 백업·가져오기, 확인 기반 초기화, 앱 캐시 관리 |
| 다국어 | 한국어·영어·일본어 |

## 설치 및 요구사항

| 항목 | 요구사항 |
| --- | --- |
| 운영체제 | **macOS 27.2 이상** |
| 아키텍처 | Apple Silicon ARM64 |
| 검증 기기 | MacBook Air M1 / RAM 8GB, macOS 27.2 |
| AI 자막 | macOS 언어 모델 설치 및 음성 인식·앱 오디오 권한 필요 |

1. [최신 정식 릴리즈](https://github.com/Michael09011/VION-Native/releases/latest)에서 ARM64 DMG를 다운로드합니다.
2. 함께 제공되는 `SHA256SUMS.txt`로 DMG의 SHA-256을 확인합니다.
3. DMG를 열고 VION Native를 Applications 폴더로 이동합니다.

> 배포 바이너리는 macOS 27.2 이상의 네이티브 의존성을 사용합니다. 소스의 배포 대상은 macOS 26이지만 26.x용 패키지와 Intel Mac은 지원하지 않습니다. 현재 배포판은 ad-hoc 서명되었으며 Apple Developer ID 서명 및 공증은 적용되지 않았습니다. macOS 보안 정책 우회는 포함하지 않습니다.

## 온디바이스 AI 자막과 개인정보

- Apple의 Speech 및 Translation 프레임워크를 사용합니다. 지원 기기에서는 Foundation Models를 선택적으로 활용합니다.
- 필요한 언어 모델은 macOS에서 관리합니다. 모델 설치 후 음성 인식 및 번역은 기기에서 처리됩니다.
- 광고, 구독, 강제 로그인, 추적, 유료 API 및 외부 AI 서버를 사용하지 않습니다.
- 플레이리스트와 시청 정보는 로컬에 보관합니다. 스트림 주소·HTTP 헤더는 소유자만 접근할 수 있는 로컬 JSON에 저장되며 **앱 자체 암호화는 적용되지 않습니다.**
- 재생 권한이 있는 사용자 제공 스트림만 등록해 사용하세요. 방송 채널이나 영상 콘텐츠는 앱에 포함하지 않습니다.

## 빌드 및 검증

Swift 6 및 macOS Command Line Tools로 실제 Apple Silicon Mac에서 빌드합니다. 전체 Xcode 설치와 GitHub Actions는 필요하지 않습니다.

```bash
./scripts/check-env.sh
./scripts/setup.sh
./scripts/test.sh
./scripts/build.sh
./scripts/package.sh
```

배포용 DMG에는 정확히 일치하는 네이티브 의존성의 소스·패치와 라이선스를 제공해야 합니다. 기본 패키징은 로컬 평가용이며, 공개 배포 절차는 [빌드 가이드](docs/swift-native/BUILD.md)와 [라이선스 안내](LICENSING.md)를 확인하세요.

### 1.0.1 검증 결과

| 환경 | 결과 |
| --- | --- |
| M1 Mac | 자동화 테스트 73/73 통과 |
| Linux | 68개 통과 · 실패 0 · Mac 실제 프로필 테스트 1개 제외 |

M1에서 합성 H.264·HEVC 재생, 일본어 음성 인식 및 한국어 번역, 네트워크 장애 복구, 플레이리스트·EPG 갱신, GitHub 업데이트 다운로드 및 취소를 검증했습니다. 실제 장시간 방송·절전 복귀, 전체 코덱 및 프로토콜, macOS 26.x는 검증되지 않았습니다.

## 개발 문서

- [기능 동등성 비교표](docs/FEATURE-PARITY.md) · [테스트 보고서](docs/TEST-REPORT.md) · [릴리즈 체크리스트](docs/RELEASE-CHECKLIST.md)
- [빌드 가이드](docs/swift-native/BUILD.md) · [기존 개발 상태](docs/swift-native/STATUS.md) · [디자인 명세](docs/swift-native/DESIGN.md)
- [온디바이스 자막 기술 조사](docs/swift-native/CAPTION-RESEARCH.md) · [문장형 번역 실험](docs/swift-native/CAPTION-GROUPING-EXPERIMENT.md)
- [변경 이력](CHANGELOG.md) · [1.0.1 릴리즈 노트](docs/release-notes-1.0.1.md)

## 라이선스

VION Native는 **GPL-3.0-or-later** 라이선스로 배포됩니다.

[라이선스](LICENSE) · [서드파티 고지](THIRD_PARTY_NOTICES.md) · [대응 소스 및 재배포 안내](LICENSING.md)

<div align="center"><sub>VION Native · Watch beyond.</sub></div>
