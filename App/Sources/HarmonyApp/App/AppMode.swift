/// The app's global mode, picked from the sidebar title. In Work every new
/// conversation is a Work one; in Chat the new-chat title picks per chat.
enum AppMode: String, CaseIterable {
  case chat
  case work
}
