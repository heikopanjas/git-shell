/// Progress of one read (refs or history) for the selected repository.
enum LoadState: Equatable {
    case idle
    case loading
    case loaded
    case failed(String)
}
