//! What moving some copies of a group frees once the Trash is emptied (R4,
//! R7), for any keeper. A copy's own private bytes count. A copy that is a
//! full APFS clone frees nothing while another member of its clone family
//! stays: with the keeper in the family it can never free anything and is
//! locked; otherwise the family frees one copy's blocks once every member
//! goes. A hard-linked copy with a link outside the scan is locked too.

use std::collections::HashMap;

use crate::clean::freed_size::Sharing;
use crate::clean::private_size::PrivateSize;

use super::DuplicateGroup;

/// Why a copy cannot be picked with the chosen keeper.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Lock {
    /// It is an APFS clone of the copy that stays: its blocks stay too.
    SharesBlocksWithKept,
    /// A hard link or a clone of it lies outside this group, and keeps its
    /// blocks.
    SharesBlocksOutside,
    /// It lies in a folder of a folder group, and goes only with it.
    InFolderGroup,
    /// It is on another drive, which may have no Trash to put it back from.
    OnAnotherDrive,
}

/// One member with the chosen keeper.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct MemberFigure {
    /// What moving it alone frees; 0 for the keeper, a locked copy, and a
    /// clone whose family frees only together.
    pub frees: u64,
    pub lock: Option<Lock>,
}

/// A selection of one group.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Evaluation {
    /// What moving the picked copies frees.
    pub frees: PrivateSize,
    /// Per member, in `members` order.
    pub members: Vec<MemberFigure>,
}

impl DuplicateGroup {
    /// The figures with `keeper` staying and the copies at `picked` moving.
    /// The keeper and locked copies in `picked` count nothing.
    pub fn evaluate(&self, keeper: usize, picked: &[usize]) -> Evaluation {
        let family_of = |i: usize| match self.members[i].sharing {
            Sharing::Clone { id, members } => Some(((self.members[i].device, id), members)),
            _ => None,
        };
        let mut in_group: HashMap<(u64, u64), u64> = HashMap::new();
        for i in 0..self.members.len() {
            if let Some((key, _)) = family_of(i) {
                *in_group.entry(key).or_default() += 1;
            }
        }
        let keeper_family = family_of(keeper).map(|(key, _)| key);
        let mut figures = Vec::with_capacity(self.members.len());
        for (i, member) in self.members.iter().enumerate() {
            if i == keeper {
                figures.push(MemberFigure {
                    frees: 0,
                    lock: None,
                });
                continue;
            }
            let links_met = 1 + member.other_links.len() as u64;
            let lock = if member.on_another_drive {
                Some(Lock::OnAnotherDrive)
            } else if member.in_folder_group {
                Some(Lock::InFolderGroup)
            } else if member.nlink > links_met {
                Some(Lock::SharesBlocksOutside)
            } else {
                match family_of(i) {
                    Some((key, _)) if Some(key) == keeper_family => {
                        Some(Lock::SharesBlocksWithKept)
                    }
                    Some((key, total)) if in_group.get(&key).copied().unwrap_or(0) < total => {
                        Some(Lock::SharesBlocksOutside)
                    }
                    _ => None,
                }
            };
            let frees = match (lock, member.sharing) {
                (Some(_), _) | (None, Sharing::Clone { .. }) => 0,
                (None, Sharing::Partial { private }) => private.min(member.allocated),
                (None, Sharing::Unshared | Sharing::Unknown) => member.allocated,
            };
            figures.push(MemberFigure { frees, lock });
        }
        let mut total = PrivateSize {
            bytes: 0,
            exact: true,
        };
        // Per clone family: its members picked, and one member's blocks.
        let mut families: HashMap<(u64, u64), (u64, u64, u64)> = HashMap::new();
        let mut counted = vec![false; self.members.len()];
        for &i in picked {
            if i >= self.members.len() || i == keeper || counted[i] {
                continue;
            }
            counted[i] = true;
            let figure = figures[i];
            if figure.lock.is_some() {
                continue;
            }
            let member = &self.members[i];
            match family_of(i) {
                Some((key, size)) => {
                    let entry = families.entry(key).or_insert((0, size, 0));
                    entry.0 += 1;
                    entry.2 = entry.2.max(member.allocated);
                }
                None => {
                    total.bytes = total.bytes.saturating_add(figure.frees);
                    total.exact &= member.sharing != Sharing::Unknown;
                }
            }
        }
        for (picked, size, allocated) in families.into_values() {
            if picked >= size {
                total.bytes = total.bytes.saturating_add(allocated);
            }
        }
        Evaluation {
            frees: total,
            members: figures,
        }
    }

    /// Every copy but the keeper, the whole group's pick.
    pub fn all_copies(&self, keeper: usize) -> Vec<usize> {
        (0..self.members.len()).filter(|&i| i != keeper).collect()
    }
}
