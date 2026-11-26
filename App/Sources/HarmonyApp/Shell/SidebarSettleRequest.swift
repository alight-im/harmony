/// A request to snap the sidebar to open or closed after its animation ends.
///
/// The shell runs it from a `.task(id:)`; a new request, or clearing it,
/// cancels the previous one. `serial` makes two requests for the same state differ.
struct SidebarSettleRequest: Hashable {
  var open: Bool
  var serial: Int
}
