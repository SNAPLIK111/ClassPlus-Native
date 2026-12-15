import Foundation
struct ChatRef: Codable, Hashable, Identifiable {
    var kind:String
    var peer:Int
    var title:String
    var subtitle:String=""
    var avatar:String?=nil
    var state:String="active"
    var owner:Int=0
    var last_text:String=""
    var last_created:Int=0
    var pinned:Int=0
    var archived:Int=0
    var folder:String=""
    var id:String {kind+":"+String(peer)}
    var target:[String:Any] {["kind":kind,"peer":peer]}
}
struct ChatFile:Codable {let name:String;let mime:String;let size:Int}
struct FilePayload:Codable {let name:String;let mime:String;let content:String}
struct ChatReaction:Codable,Identifiable {let emoji:String;let count:Int;let mine:Int;var id:String{emoji}}
struct ChatMessage:Codable,Identifiable,Equatable {
    let id:Int;let sender:Int;let recipient:Int;let text:String;let created:Int;let sender_name:String
    let edited:Int?;let reply_to:Int?;let reply_text:String?;let forwarded:String?;let sticker:String?
    let file:ChatFile?;let reactions:[ChatReaction]
    static func ==(a:Self,b:Self)->Bool{a.id==b.id && a.text==b.text && a.edited==b.edited && a.reactions.map{"\($0.emoji)\($0.count)\($0.mine)"}==b.reactions.map{"\($0.emoji)\($0.count)\($0.mine)"}}
    var summary:String {text.isEmpty ? (sticker ?? file?.name ?? "Сообщение"):text}
}
struct ChatPage:Decodable {
    let messages:[ChatMessage];let online:Bool;let typing:Bool;let pinned:Int?;let can_write:Bool;let has_more:Bool
}
struct ChannelEntry:Decodable,Identifiable {let id:Int;let title:String;let owner:Int;let joined:Int}
struct PrivacyState:Decodable {let show_online:Bool;let allow_dm:Bool;let has_email:Bool;let blocked:[Person]}
struct CallTicket:Decodable,Identifiable {let id:String;let url:String;let token:String;let video:Bool}
struct IncomingCall:Decodable,Identifiable {let id:String;let video:Int;let caller_name:String}
let chatEmoji=["👍","❤️","😂","🔥","😮","😢","👏","🎉"]
func chatQuery(_ values:[String:String])->String {
    var c=URLComponents();c.queryItems=values.map{URLQueryItem(name:$0.key,value:$0.value)}
    return c.string ?? ""
}
