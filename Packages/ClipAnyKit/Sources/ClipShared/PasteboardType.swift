/// Pasteboard type identifiers clipAny looks at (UTIs as raw strings, so that
/// non-UI modules need neither AppKit nor UniformTypeIdentifiers).
public enum PasteboardType {
    public static let plainText = "public.utf8-plain-text"
    public static let rtf = "public.rtf"
    public static let rtfd = "com.apple.flat-rtfd"
    public static let html = "public.html"
    public static let fileURL = "public.file-url"
    /// Finder's legacy list of every copied file's path, on the first pasteboard item.
    public static let legacyFilenames = "NSFilenamesPboardType"
    public static let url = "public.url"
    public static let png = "public.png"
    public static let tiff = "public.tiff"
    public static let jpeg = "public.jpeg"
    public static let heic = "public.heic"
    /// Image types in the de-duplication preference order (architecture §4.3).
    public static let imagePreference = [png, tiff, jpeg, heic]
}
