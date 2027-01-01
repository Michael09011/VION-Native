// SPDX-License-Identifier: GPL-3.0-or-later
// Recreate the current VION SwiftUI brand tile at macOS icon dimensions.
import AppKit
let size=1024
let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:size,pixelsHigh:size,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:bitmap)
let rect=NSRect(x:96,y:96,width:832,height:832)
let tile=NSBezierPath(roundedRect:rect,xRadius:208,yRadius:208)
let gradient=NSGradient(starting:NSColor(srgbRed:121/255,green:85/255,blue:245/255,alpha:1),ending:NSColor(srgbRed:82/255,green:104/255,blue:232/255,alpha:1))!
gradient.draw(in:tile,angle:0)
let mark=NSAttributedString(string:"V",attributes:[.font:NSFont.systemFont(ofSize:520,weight:.black),.foregroundColor:NSColor(srgbRed:241/255,green:245/255,blue:249/255,alpha:1)])
let extent=mark.size()
mark.draw(at:NSPoint(x:(1024-extent.width)/2,y:(1024-extent.height)/2))
NSGraphicsContext.restoreGraphicsState()
try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:CommandLine.arguments[1]))
