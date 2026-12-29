///|
/// The low thirteen bits correspond to ordinary network requests. Special
/// requests and page directives must be opted into explicitly.
const DEFAULT_RESOURCE_MASK : UInt32 = 0x1fffU

///|
const BIT_POPUP : UInt32 = 0x2000U

///|
const BIT_DOCUMENT : UInt32 = 0x4000U

///|
const BIT_ELEMHIDE : UInt32 = 0x8000U

///|
const BIT_GENERICHIDE : UInt32 = 0x10000U

///|
const BIT_GENERICBLOCK : UInt32 = 0x20000U

///|
fn ResourceType::bit(self : ResourceType) -> UInt32 {
  match self {
    Script => 1U
    Image => 2U
    Stylesheet => 4U
    Object => 8U
    XmlHttpRequest => 16U
    Subdocument => 32U
    Font => 64U
    Media => 128U
    WebSocket => 256U
    WebRtc => 512U
    Ping => 1024U
    WebBundle => 2048U
    Other => 4096U
    Popup => BIT_POPUP
    Document => BIT_DOCUMENT
  }
}

///|
fn option_bit(name : StringView) -> UInt32? {
  let kind : ResourceType = match name {
    "script" => Script
    "image" => Image
    "stylesheet" => Stylesheet
    "object" => Object
    "xmlhttprequest" => XmlHttpRequest
    "subdocument" => Subdocument
    "font" => Font
    "media" => Media
    "websocket" => WebSocket
    "webrtc" => WebRtc
    "ping" => Ping
    "webbundle" => WebBundle
    "other" => Other
    "popup" => Popup
    "document" => Document
    "elemhide" => return Some(BIT_ELEMHIDE)
    "generichide" => return Some(BIT_GENERICHIDE)
    "genericblock" => return Some(BIT_GENERICBLOCK)
    _ => return None
  }
  Some(kind.bit())
}
