use super::*;

#[test]
fn a_path_that_is_not_a_folder_of_the_disk_is_refused() {
    let session = TinySession::new();
    for bad in ["relative", "/"] {
        let refused = session.set_left_out_folders(vec![bad.into()]);
        assert!(
            matches!(refused, Err(FfiError::InvalidInput { .. })),
            "{bad}"
        );
    }
    assert!(session.left_out_folders().is_empty());
}

#[test]
fn the_list_is_not_changed_under_a_running_scan() {
    let session = TinySession::new();
    let _scan = session
        .begin_scan(crate::session::ScanSlot::Duplicates)
        .unwrap();
    let refused = session.set_left_out_folders(vec!["/Users/x/keep".into()]);
    assert!(matches!(refused, Err(FfiError::Busy)));
    assert!(session.left_out_folders().is_empty());
}
