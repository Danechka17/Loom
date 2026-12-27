//! `Command::Glass` without a window: the flat panel. With no window to blur
//! the backdrop, the window paints the panel's shadow and then its fill and
//! rim, as the list describes them; nothing is computed here that
//! `list::Glass` does not already say. The frost is the window's blur of the
//! backdrop and is left out, as there; a lens program is refused by name.

use super::{PaintError, Painter};
use crate::{geometry::Edges, list::Glass, picture_layer::PictureLayer};

impl Painter<'_> {
    pub(super) fn glass(&self, image: &mut PictureLayer, glass: Glass, clip: Edges) -> Result<(), PaintError> {
        if glass.program.count > 0 {
            return Err(PaintError::Unsupported("glass lens"));
        }
        if let Some(shadow) = glass.shadow() {
            self.box_shadow(image, shadow, clip)?;
        }
        self.quad(image, glass.panel, clip)
    }
}
