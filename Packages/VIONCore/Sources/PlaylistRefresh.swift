// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

public enum PlaylistRefresh {
    public static func canRefresh(_ source:Playlist)->Bool {
        if source.kind=="remote" {return !PlaylistParser.address(source.location,webOnly:true).isEmpty}
        return source.kind=="local" && !source.location.isEmpty && source.location.hasPrefix("/")
    }
    /// Read only the registered source. Preserve original location across HTTP redirects.
    public static func fetch(_ source:Playlist)async throws->Playlist{
        guard canRefresh(source) else{throw VIONError.denied}
        if source.kind=="remote",let url=URL(string:source.location){
            let (bytes,base)=try await LimitedDownload(limit:PlaylistParser.limit).fetch(url)
            return try PlaylistParser.parse(bytes,name:source.name,base:base)
        }
        let file=URL(fileURLWithPath:source.location)
        return try PlaylistParser.parse(BoundedData.read(file,limit:PlaylistParser.limit),name:source.name)
    }
}
