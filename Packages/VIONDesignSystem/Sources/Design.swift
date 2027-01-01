// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
public enum VIONTheme {
    public static let background=Color(red:11/255,green:17/255,blue:28/255)
    public static let sidebar=Color(red:20/255,green:29/255,blue:43/255)
    public static let card=Color(red:25/255,green:35/255,blue:51/255)
    public static let accent=Color(red:121/255,green:85/255,blue:245/255)
    public static let accent2=Color(red:82/255,green:104/255,blue:232/255)
    public static let text=Color(red:241/255,green:245/255,blue:249/255)
    public static let muted=Color(red:148/255,green:163/255,blue:184/255)
    public static let normal=Color(red:34/255,green:197/255,blue:94/255)
    public static let error=Color(red:255/255,green:54/255,blue:87/255)
    public static let border=Color.white.opacity(0.08)
    public static let gradient=LinearGradient(colors:[accent,accent2],startPoint:.leading,endPoint:.trailing)
}
public struct VIONCard<Content:View>:View {
    let content:Content
    public init(@ViewBuilder _ content:()->Content){self.content=content()}
    public var body:some View{content.padding(14).background(VIONTheme.card,in:RoundedRectangle(cornerRadius:14)).overlay(RoundedRectangle(cornerRadius:14).stroke(VIONTheme.border,lineWidth:1))}
}
public struct Brand: View {
    public init(){}
    public var body:some View{HStack(spacing:8){Text("V").font(.system(size:20,weight:.black)).frame(width:32,height:32).background(VIONTheme.gradient,in:RoundedRectangle(cornerRadius:8));VStack(alignment:.leading,spacing:1){Text("VION").font(.system(size:19,weight:.bold));Text("Watch beyond.").font(.caption2).foregroundStyle(VIONTheme.muted)}}.foregroundStyle(VIONTheme.text)}
}
public struct L10n:Sendable {
    public var language:String
    public init(_ language:String){self.language=language}
    public func t(_ key:String)->String{
        let d:[String:[String]]=[
            "recoverEndpoints":["기존 채널 주소 복구","Recover saved channels","保存済みチャンネルを復旧"],"oldEndpointMissing":["일부 이전 채널 주소를 복구하지 못했어. 기존 플레이리스트를 다시 추가하거나 설정에서 복구를 시도해 줘. 원본 데이터는 보존됐어.","Some previous channel addresses could not be recovered. Re-add the source or retry in Settings. Original data is preserved.","一部のチャンネルURLを復旧できませんでした。ソースを再追加するか設定から再試行してください。元データは保持されています。"],"prepareTranslation":["번역 모델 준비 / 설치","Prepare / install translation model","翻訳モデルを準備・インストール"],"translationPreparationFailed":["번역 모델 준비에 실패했어. Apple 모델 설치 상태를 확인해 줘.","Could not prepare translation model. Check Apple language assets.","翻訳モデルの準備に失敗しました。Appleの言語モデルを確認してください。"],"trans_off":["번역 끔","Translation off","翻訳オフ"],"trans_waiting":["번역할 확정 문장 대기 중","Waiting for finalized speech","確定文待機中"],"trans_working":["번역 중","Translating","翻訳中"],"trans_translated":["번역 완료","Translation received","翻訳完了"],"trans_failed":["번역 오류","Translation failed","翻訳エラー"],"trans_unavailable":["번역 모델 미설치","Translation model not installed","翻訳モデル未導入"],"videoFullscreen":["영상 전체화면","Video fullscreen","映像全画面"],"assetDownloading":["음성 모델 설치 중","Installing speech model","音声モデルをインストール中"],"cap_off":["자막 꺼짐","Captions off","字幕オフ"],"cap_preparing":["자막 준비 중","Preparing captions","字幕準備中"],"cap_missingSpeechModel":["음성 인식 모델 미설치","Speech model not installed","音声認識モデル未導入"],"cap_notAuthorized":["음성 인식 권한 필요","Speech permission required","音声認識の許可が必要"],"cap_unavailable":["음성 인식 미지원","Speech unavailable","音声認識未対応"],"cap_listening":["음성 인식 대기 중","Waiting for speech","音声認識待機中"],"cap_recognized":["음성 인식 성공","Speech recognized","音声認識成功"],"cap_failed":["자막 처리 오류","Caption processing error","字幕処理エラー"],"headerSettings":["채널 헤더 설정","Channel headers","チャンネルヘッダー設定"],"headerHelp":["선택한 채널에만 적용되며 다음 재생부터 사용돼.","For this channel only, applied on next play.","このチャンネルの次回再生から適用。"],"headerInvalid":["헤더 형식이 올바르지 않아. HTTP(S) 주소와 제어문자를 확인해.","Invalid header; check HTTP(S) URLs and control characters.","ヘッダー形式が無効です。HTTP(S) URLを確認してください。"],"home":["홈","Home","ホーム"],"live":["실시간 TV","Live TV","ライブTV"],"all":["전체 채널","All channels","全チャンネル"],"favorites":["즐겨찾기","Favorites","お気に入り"],"recent":["최근 시청","Recently watched","最近視聴"],"epg":["EPG 편성표","TV guide","番組表"],"playlists":["플레이리스트","Playlists","プレイリスト"],"settings":["설정","Settings","設定"],"diagnostics":["진단 / 상태","Diagnostics","診断 / 状態"],"search":["채널, 프로그램 검색","Search channels & programmes","チャンネル・番組検索"],"welcome":["VION에 오신 것을 환영합니다.","Welcome to VION.","VIONへようこそ。"],"watch":["지금 시청","Watch now","今すぐ視聴"],"empty":["플레이리스트를 추가해 시청을 시작하세요.","Add a playlist to start watching.","プレイリストを追加して視聴を開始。"],"add":["플레이리스트 추가","Add playlist","プレイリスト追加"],"recommend":["추천 채널","Featured channels","おすすめチャンネル"],"channelList":["채널 목록","Channels","チャンネル"],"country":["국가","Country","国"],"category":["카테고리","Category","カテゴリー"],"any":["전체","All","すべて"],"noEPG":["편성 정보 없음","No guide data","番組情報なし"],"idle":["대기","Idle","待機中"],"loading":["연결 중","Connecting","接続中"],"playing":["재생 중","Playing","再生中"],"paused":["일시정지","Paused","一時停止"],"buffering":["버퍼링","Buffering","バッファリング"],"failed":["오류","Error","エラー"],"select":["채널 선택","Choose a channel","チャンネル選択"],"addFile":["파일 가져오기","Import file","ファイルを読み込み"],"addURL":["URL 추가","Add URL","URL追加"],"importLegacy":["기존 VION 데이터 가져오기","Import existing VION","既存VIONのデータを移行"],"epgFile":["EPG 파일 추가","Import EPG file","EPGファイル追加"],"epgURL":["EPG URL 추가","Add EPG URL","EPG URL追加"],"captions":["AI 자막","AI captions","AI字幕"],"captionSource":["인식 언어","Speech language","認識言語"],"captionTarget":["번역 언어","Translation language","翻訳言語"],"correction":["온디바이스 문맥 보정 (실험)","On-device correction (experimental)","オンデバイス補正 (実験)"],"downloadSpeech":["음성 모델 설치","Install speech assets","音声モデルをインストール"],"export":["자막 내보내기","Export captions","字幕をエクスポート"],"summary":["방송 요약","Summarize broadcast","番組を要約"],"original":["원문","Original","原文"],"translation":["번역","Translation","翻訳"],"liveBadge":["LIVE","LIVE","LIVE"],"cancel":["취소","Cancel","キャンセル"],"save":["저장","Save","保存"],"name":["이름","Name","名前"],"url":["주소","URL","URL"],"remove":["삭제","Remove","削除"],"rename":["이름 변경","Rename","名前を変更"],"refresh":["새로고침","Refresh","更新"],"direct":["개별 스트림","Direct stream","直接ストリーム"],"unavailable":["미검증 / 준비되지 않음","Unverified / unavailable","未検証 / 利用不可"],"programInfo":["프로그램 정보","Programme info","番組情報"],"mapped":["편성표 매핑","Guide mapping","番組表マッピング"]
        ];let index=language=="en" ? 1:language=="ja" ? 2:0
        return d[key]?[index] ?? key
    }
}
