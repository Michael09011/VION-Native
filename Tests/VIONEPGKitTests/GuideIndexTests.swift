import Foundation
import Testing
import VIONCore
@testable import VIONEPGKit

struct GuideIndexTests {
    @Test func indexPreservesMappingAndAmbiguity() throws {
        let guide = Guide(stations:[
            "a:tbs":["TBS", "TBS HD"],
            "b:tbs":["TBS News"],
            "c:ntv":["日本テレビ"],
            "d:news":["News HD"],
            "e:news":["news"]
        ],mapping:["manual":"b:tbs"])
        let index = GuideIndex(guide)
        let channels = [
            Channel(id:"manual",name:"TBS",url:"",tvgID:"tbs"),
            Channel(name:"TBS",url:"",tvgID:"tbs"),
            Channel(name:"Unmatched",url:"",tvgID:"tbs"),
            Channel(name:"NTV",url:""),
            Channel(name:"News",url:""),
            Channel(name:"TBS",url:"",aliases:["TBS News"]),
            Channel(name:"Unmatched",url:"",epgID:"c:ntv")
        ]
        #expect(channels.map { index.resolve($0) } == channels.map { guide.resolve($0) })
        #expect(index.resolve(channels[0]) == "b:tbs")
        #expect(index.resolve(channels[2]) == nil)
        #expect(index.resolve(channels[4]) == nil)
    }

    @Test func indexedTimelineOverlapsAndBoundaries() {
        let base = Date(timeIntervalSince1970: 1000)
        func p(_ station:String,_ start:Double,_ stop:Double,_ title:String)->Programme{
            Programme(station:station,start:base.addingTimeInterval(start),stop:base.addingTimeInterval(stop),titles:[.init("en",title)])
        }
        let rows = [p("a",0,100,"Long"),p("a",10,20,"Short"),p("a",60,90,"Overlap"),p("a",100,120,"Next"),
                    p("b",0,100,"Other")]
        let guide = Guide(stations:["a":["A"],"b":["B"]],programmes:rows)
        let index = GuideIndex(guide)
        let ch = Channel(name:"A",url:"",tvgID:"a")
        for offset in [-1.0,0,20,80,99,100,120] {
            let now = base.addingTimeInterval(offset)
            #expect(index.current(ch,at:now) == guide.current(ch,at:now))
            #expect(index.next(ch,at:now) == guide.next(ch,at:now))
        }
        let from = base.addingTimeInterval(25), to = base.addingTimeInterval(100)
        #expect(index.schedule(ch,from:from,to:to) == guide.schedule(ch,from:from,to:to))
        let pair = index.currentAndNext(ch,at:base.addingTimeInterval(99))
        #expect(pair.current?.title(language:"en") == "Long")
        #expect(pair.next?.title(language:"en") == "Next")
        #expect(index.schedule(ch,from:to,to:from).isEmpty)
    }
}
