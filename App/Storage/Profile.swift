import Foundation

enum ProfileStore {
    static var url: URL { Library.folder.appending(path:"profile-v2.json") }
    static var legacy: URL { Library.folder.appending(path:"neutral.json") }
    static func load() -> FaceProfile? {
        guard let data = try? Data(contentsOf:url) else { return nil }
        return FaceProfile.load(data)
    }
    static func save(_ profile: FaceProfile) throws {
        var folder = Library.folder
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try folder.setResourceValues(flags)
        try profile.write(to:url)
        try? FileManager.default.removeItem(at:legacy)
    }
    static func delete() throws {
        for file in [legacy,url] where FileManager.default.fileExists(atPath:file.path) {
            try FileManager.default.removeItem(at:file)
        }
    }
}
