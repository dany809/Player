# Visual redesign and lyrics. Runs after every other 5.0 patch.
import pathlib, shutil

root = pathlib.Path('Player-Yattee/Yattee')
shutil.copy('redesign/PlayerVisualStyle.swift', root / 'Views/Components/PlayerVisualStyle.swift')
shutil.copy('redesign/PlayerLyrics.swift', root / 'Views/Components/PlayerLyrics.swift')

mini = root / 'Views/Player/MiniPlayerView.swift'
text = mini.read_text()

def swap(old, new):
    global text
    assert old in text, 'mini player changed: ' + old[:60]
    text = text.replace(old, new)

# Square-cornered artwork, softer bar, no accent outlines.
swap('.frame(width: 64, height: 36)\n                        .clipShape(RoundedRectangle(cornerRadius: 6))',
     '.frame(width: 64, height: 36)\n                        .clipShape(RoundedRectangle(cornerRadius: 8))')
swap('.reportsMiniPlayerVideoFrame(cornerRadius: 6,', '.reportsMiniPlayerVideoFrame(cornerRadius: 8,')
swap('.strokeBorder(Color.playerReadableAccent.opacity(0.14), lineWidth: 1)', '.strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)')
swap('.strokeBorder(Color.playerReadableAccent.opacity(0.22), lineWidth: 1)', '.strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)')
mini.write_text(text)
print('Redesign and lyrics applied.')
