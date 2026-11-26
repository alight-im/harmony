/// What the librarian's `file_memories` call handed over.
actor FiledMemories {
  private(set) var input: FileMemoriesInput?

  func set(_ input: FileMemoriesInput) {
    self.input = input
  }
}
