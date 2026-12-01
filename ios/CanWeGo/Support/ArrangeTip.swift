import SwiftUI
import TipKit

/// Places can be put in your own order by touch-and-hold, which nothing on
/// screen shows. `LibraryView` offers it on the full Places list once
/// there are two to move and no other tip is up; gone after the first
/// move or once closed.
struct ArrangeTip: Tip {
    var title: Text { Text("Put places in your order") }
    var message: Text? { Text("Touch and hold one, then drag it.") }
    var image: Image? { Image(systemName: "arrow.up.arrow.down") }
}
