//! What kind of file a group holds, for the page's kind chips: photo, video,
//! document, archive, other. Decided from the extension of the first member.

use std::path::Path;

use crate::clean::large_files::lens::ARCHIVE_EXTENSIONS;
use crate::clean::large_files::VIDEO_EXTENSIONS;

const PHOTO_EXTENSIONS: &[&str] = &[
    "jpg", "jpeg", "png", "heic", "heif", "gif", "tif", "tiff", "webp", "bmp", "dng", "raw", "cr2",
    "cr3", "nef", "arw", "orf", "raf", "rw2", "psd",
];
const DOCUMENT_EXTENSIONS: &[&str] = &[
    "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "key", "pages", "numbers", "txt", "rtf",
    "md", "csv", "odt", "ods", "odp", "epub",
];

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum Kind {
    Photo,
    Video,
    Document,
    Archive,
    Other,
}

impl Kind {
    /// The stable identifier the clients key on.
    pub fn id(self) -> &'static str {
        match self {
            Self::Photo => "photo",
            Self::Video => "video",
            Self::Document => "document",
            Self::Archive => "archive",
            Self::Other => "other",
        }
    }

    pub fn of_path(path: &Path) -> Self {
        let Some(extension) = path
            .extension()
            .and_then(|e| e.to_str())
            .map(str::to_lowercase)
        else {
            return Self::Other;
        };
        let is = |list: &[&str]| list.contains(&extension.as_str());
        if is(PHOTO_EXTENSIONS) {
            Self::Photo
        } else if is(VIDEO_EXTENSIONS) {
            Self::Video
        } else if is(DOCUMENT_EXTENSIONS) {
            Self::Document
        } else if is(ARCHIVE_EXTENSIONS) {
            Self::Archive
        } else {
            Self::Other
        }
    }
}
