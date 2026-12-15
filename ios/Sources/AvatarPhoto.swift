import SwiftUI
import UIKit
import ImageIO
enum AvatarEncoder {
    static func encode(_ bytes:Data) -> String? {
        guard let source=CGImageSourceCreateWithData(bytes as CFData,nil),
              let image=CGImageSourceCreateThumbnailAtIndex(source,0,[
                kCGImageSourceCreateThumbnailFromImageAlways:true,
                kCGImageSourceCreateThumbnailWithTransform:true,
                kCGImageSourceThumbnailMaxPixelSize:384
              ] as CFDictionary) else { return nil }
        let ui=UIImage(cgImage:image)
        let size=CGFloat(192)
        let scale=max(size/ui.size.width,size/ui.size.height)
        let w=ui.size.width*scale,h=ui.size.height*scale
        let config=UIGraphicsImageRendererFormat();config.scale=1;config.opaque=true
        let result=UIGraphicsImageRenderer(size:CGSize(width:size,height:size),format:config).image { _ in
            ui.draw(in:CGRect(x:(size-w)/2,y:(size-h)/2,width:w,height:h))
        }
        return result.jpegData(compressionQuality:0.8)?.base64EncodedString()
    }
}
struct ProfilePhotoView:View {
    let photo:String?
    let fallback:Int
    var body: some View {
        Group {
            if let photo,let bytes=Data(base64Encoded:photo),let img=UIImage(data:bytes) {
                Image(uiImage:img).resizable().scaledToFill()
            } else {
                Image("avatar\(fallback)").resizable().scaledToFit()
            }
        }.frame(width:92,height:92).clipShape(Circle())
    }
}
