#!/usr/bin/env python3
"""Deterministic Swift/ObjC token utilities. Never modify inputs or sys.path."""
from dataclasses import dataclass
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
UPSTREAM = ROOT / 'Upstream'
PREFIX = 'I27TB'
TYPE_WORDS = {'class', 'struct', 'enum', 'protocol', 'typealias'}
NON_NAMES = {'func', 'var', 'let', 'subscript', 'init', 'deinit'}


def sha(data):
    return hashlib.sha256(data).hexdigest()


def json_bytes(value):
    return (json.dumps(value, ensure_ascii=False, indent=2, sort_keys=True) + '\n').encode()


@dataclass(frozen=True)
class Token:
    kind: str
    text: str
    start: int
    end: int


def tokenize(text, swift=True):
    """Lossless tokens, including raw/multiline strings and Swift interpolations.

    Literal/comment bytes are opaque. Interpolation expressions are code, not
    literal text: references inside them must follow renamed declarations.
    C/ObjC character literals are opaque too. Unsupported/unterminated literals
    fail closed instead of accidentally rewriting their contents.
    """
    result = []
    size = len(text)

    def emit(kind, a, b):
        result.append(Token(kind, text[a:b], a, b))

    def string(i, hashes=0, char=False):
        begin = i
        quote_at = i + hashes
        quote = "'" if char else ('"""' if text.startswith('"""', quote_at) and swift else '"')
        close = quote + '#' * hashes
        escape = '\\' + '#' * hashes
        i = quote_at + len(quote)
        piece = begin
        while i < size:
            if text.startswith(close, i):
                i += len(close)
                emit('literal', piece, i)
                return i
            if text.startswith(escape, i):
                after = i + len(escape)
                if swift and not char and text.startswith('(', after):
                    emit('literal', piece, after)
                    emit('punct', after, after + 1)
                    i = code(after + 1, interpolation=True)
                    piece = i
                    continue
                i = after + 1
            else:
                i += 1
        raise ValueError('Unterminated string at offset %d' % begin)

    def code(i, interpolation=False):
        parens = 1 if interpolation else 0
        while i < size:
            begin = i
            c = text[i]
            if c.isspace():
                i += 1
                while i < size and text[i].isspace():
                    i += 1
                emit('space', begin, i)
            elif text.startswith('//', i):
                end = text.find('\n', i)
                i = size if end < 0 else end
                emit('comment', begin, i)
            elif text.startswith('/*', i):
                i += 2
                depth = 1
                while i < size and depth:
                    if swift and text.startswith('/*', i):
                        depth += 1
                        i += 2
                    elif text.startswith('*/', i):
                        depth -= 1
                        i += 2
                    else:
                        i += 1
                if depth:
                    raise ValueError('Unterminated comment at offset %d' % begin)
                emit('comment', begin, i)
            elif c == '"' or (not swift and c == "'"):
                i = string(i, char=(c == "'"))
            elif swift and c == '#' and re.match(r'#+"', text[i:]):
                count = len(re.match(r'#+', text[i:]).group())
                i = string(i, count)
            elif c == '`' and swift:
                end = text.find('`', i + 1)
                if end < 0:
                    raise ValueError('Unterminated escaped identifier')
                i = end + 1
                emit('identifier', begin, i)
            elif c.isalpha() or c == '_':
                i += 1
                while i < size and (text[i].isalnum() or text[i] == '_'):
                    i += 1
                emit('identifier', begin, i)
            else:
                emit('punct', i, i + 1)
                i += 1
                if interpolation:
                    if c == '(':
                        parens += 1
                    elif c == ')':
                        parens -= 1
                        if not parens:
                            return i
        if interpolation:
            raise ValueError('Unterminated interpolation')
        return i

    code(0)
    assert ''.join(t.text for t in result) == text
    return result


def identifier(token):
    return token.text.strip('`')


def significant(text, swift=True):
    return [t for t in tokenize(text, swift) if t.kind not in ('space', 'comment', 'literal')]


def declarations(text):
    """Collect all custom type names, all globals, and foreign extension members.

    Nested declarations are deliberately included. No regular expression ever
    scans string/comment content, and `class func` is not a class declaration.
    Braces are tracked in token space, including interpolation expressions.
    """
    tokens = significant(text)
    types, globals_, extensions = set(), set(), set()
    scope = []
    pending_extension = None
    for i, token in enumerate(tokens):
        word = identifier(token)
        next_ = identifier(tokens[i + 1]) if i + 1 < len(tokens) else ''
        prev = tokens[i - 1].text if i else ''
        if word in TYPE_WORDS and prev != '.' and next_ not in NON_NAMES:
            if i + 1 < len(tokens) and tokens[i + 1].kind == 'identifier':
                types.add(next_)
                if not scope:
                    globals_.add(next_)
        if word == 'extension' and not scope:
            pending_extension = next_
        if word in ('func', 'var', 'let') and tokens[i + 1].kind == 'identifier':
            if not scope:
                globals_.add(next_)
            elif len(scope) == 1 and scope[0]:
                extensions.add((scope[0], next_))
        if word == '{':
            scope.append(pending_extension if not scope else None)
            pending_extension = None
        elif word == '}':
            if not scope:
                raise ValueError('Unbalanced closing brace')
            scope.pop()
    if scope:
        raise ValueError('Unbalanced opening brace')
    return types, globals_, extensions


def private_name(name):
    if name.startswith(PREFIX):
        return name
    if name.startswith('kNG'):
        return PREFIX + name[1:]
    return PREFIX + (name[2:] if name.startswith('NG') else name)


def make_mapping(swift_sources, objc_sources):
    types, globals_, ext = set(), set(), set()
    for text in swift_sources.values():
        a, b, c = declarations(text)
        types.update(a)
        globals_.update(b)
        ext.update(c)
    # These members are declared on Foundation/UIKit/CoreGraphics/Swift types,
    # whose receivers must stay Apple types. Their custom members must not.
    foreign = {(owner, name) for owner, name in ext if owner not in types}
    names = types | globals_ | {name for _, name in foreign}
    for collection, is_swift in ((swift_sources, True), (objc_sources, False)):
        for text in collection.values():
            for token in significant(text, swift=is_swift):
                if token.kind == 'identifier' and re.match(r'^(?:NG|kNG)[A-Z_]', identifier(token)):
                    names.add(identifier(token))
    mapping = {name: private_name(name) for name in sorted(names) if not name.startswith(PREFIX)}
    # It is intentional that the Swift and ObjC spelling of this one bridge
    # converge: @objc gives the Swift class its ObjC runtime name.
    inverse = {}
    for name, mapped in mapping.items():
        inverse.setdefault(mapped, []).append(name)
    for mapped, originals in inverse.items():
        if len(originals) > 1 and set(originals) != {'SystemTabsBridge', 'NGSystemTabsBridge'}:
            # NGLayout (a C hook) and nested Layout (a Swift type) are distinct.
            # Keep their identities distinct even if NG stripping would converge.
            for name in originals:
                if name.startswith(('NG', 'kNG')):
                    mapping[name] = PREFIX + '_' + name
            targets = [mapping[name] for name in originals]
            if len(targets) != len(set(targets)):
                raise ValueError('Ambiguous private name %s: %s' % (mapped, originals))
    return mapping, sorted([list(item) for item in foreign])


def rewrite(text, mapping, swift=True, foreign_members=()):
    tokens = tokenize(text, swift)
    parts, previous = [], []
    for token in tokens:
        if token.kind == 'identifier':
            name = identifier(token)
            value = mapping.get(name, name)
            if swift and len(previous) >= 2 and previous[-1].text == '.':
                # A same-spelled custom nested type must not rename, for example,
                # UIView.AnimationCurve. Foreign extension members ARE ours.
                cursor = len(previous) - 2
                while cursor >= 2 and previous[cursor - 1].text == '.':
                    cursor -= 2
                root = identifier(previous[cursor])
                apple_root = (root in {'Swift', 'Foundation', 'UIKit', 'QuartzCore',
                                      'CoreGraphics', 'Metal', 'simd', 'Dispatch'} or
                              re.match(r'^(?:UI|NS|CA|CG|CF|MTL|AV|CV|WK|MK|CT)[A-Z_]', root))
                if apple_root and root not in mapping and name not in foreign_members:
                    value = name
            parts.append('`' + value + '`' if token.text.startswith('`') else value)
        else:
            parts.append(token.text)
        if token.kind not in ('space', 'comment', 'literal'):
            previous.append(token)
    return ''.join(parts)


def hash_tree(directory):
    return {str(p.relative_to(directory)): sha(p.read_bytes())
            for p in sorted(directory.rglob('*')) if p.is_file()}


def verify_upstream():
    manifest = json.loads((ROOT / 'source-manifest.json').read_text())
    actual = hash_tree(UPSTREAM)
    if actual != manifest['files']:
        missing = sorted(set(manifest['files']) - set(actual))
        extra = sorted(set(actual) - set(manifest['files']))
        changed = sorted(k for k in actual.keys() & manifest['files'].keys()
                         if actual[k] != manifest['files'][k])
        raise ValueError('Immutable Upstream mismatch: ' + repr((missing, extra, changed)))
    vendor = UPSTREAM / 'Vendor/Theseus'
    if hash_tree(vendor) != json.loads((UPSTREAM / 'Vendor/manifest.json').read_text())['files']:
        raise ValueError('Original Theseus vendor byte manifest mismatch')
    return manifest


def original_stage():
    # Child-only sys.path changes. -I ignores PYTHONPATH/user site; -B prevents
    # __pycache__ creation anywhere in the immutable original project.
    with tempfile.TemporaryDirectory(prefix='i27tb-stage-') as tmp:
        driver = ('import runpy,sys; from pathlib import Path; '
                  'sys.path.insert(0,sys.argv[1]); '
                  'm=runpy.run_path(sys.argv[1]+"/stage.py"); '
                  'm["stage"](Path(sys.argv[2]))')
        subprocess.run([sys.executable, '-I', '-B', '-c', driver,
                        str(UPSTREAM / 'tools'), tmp], check=True)
        result = {p.name: p.read_text() for p in sorted(Path(tmp).glob('*.swift'))}
    if len(result) != 33:
        raise ValueError('Original stage must produce exactly 33 Swift files')
    tb = result['TheseusTabBar.swift']
    old_thresh = 'guard abs(luminance - adaptLevelTarget) > 0.002 || dark != adaptDarkTarget else { return }'
    new_thresh = 'guard abs(luminance - adaptLevelTarget) > 0.01 || dark != adaptDarkTarget else { return }'
    if tb.count(old_thresh) != 1:
        raise ValueError('TheseusTabBar luminance debounce anchor changed')
    tb = tb.replace(old_thresh, new_thresh, 1)
    old_trait = 'ngApplyHostedAppearance(animated: previousTraitCollection != nil)'
    new_trait = 'ngApplyHostedAppearance(animated: false)'
    if tb.count(old_trait) != 1:
        raise ValueError('TheseusTabBar hosted trait animation anchor changed')
    tb = tb.replace(old_trait, new_trait, 1)
    old_badge_prop = '    var ngBadgeColor: UIColor?\n'
    new_badge_prop = '    var ngBadgeColor: UIColor?\n    var ngBadgeImage: UIImage?\n    var ngBadgeTextColor: UIColor?\n'
    if tb.count(old_badge_prop) != 1:
        raise ValueError('TheseusTabBar ngBadgeColor prop anchor changed')
    tb = tb.replace(old_badge_prop, new_badge_prop, 1)
    old_badge_hash = '            hasher.combine(item.ngBadge)\n'
    new_badge_hash = '            hasher.combine(item.ngBadge)\n            hasher.combine(item.ngBadgeImage)\n            hasher.combine(item.ngBadgeColor)\n            hasher.combine(item.ngBadgeTextColor)\n'
    if tb.count(old_badge_hash) < 1:
        raise ValueError('TheseusTabBar ngBadge hash anchor changed')
    tb = tb.replace(old_badge_hash, new_badge_hash)
    old_badge_views = '''    private let ngBadgeLabel = UILabel()
    private let ngTwinBadge = UILabel()

    private func ngLayoutBadge(_ label: UILabel, beside icon: CGRect, width: CGFloat) {
        guard !label.isHidden else { return }
        if label.text == "\\u{200B}" {
            label.layer.cornerRadius = 4
            let x: CGFloat = min(width - 9, icon.maxX - 2)
            label.frame = CGRect(x: max(0, x), y: max(0, icon.minY), width: 8, height: 8)
            return
        }
        label.layer.cornerRadius = 8
        let textWidth: CGFloat = label.sizeThatFits(CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat(16))).width
        let w: CGFloat = min(max(16, textWidth + 8), max(16, width - 4))
        let end: CGFloat = min(width - 1, icon.midX + 9 + w / 2)
        label.frame = CGRect(x: max(0, end - w), y: max(0, icon.minY - 2), width: w, height: 16)
    }'''
    new_badge_views = '''    private let ngBadgeImageView = UIImageView()
    private let ngTwinBadgeImageView = UIImageView()
    private let ngBadgeLabel = UILabel()
    private let ngTwinBadge = UILabel()

    private func ngLayoutBadge(_ label: UILabel, imageView: UIImageView, beside icon: CGRect, width: CGFloat) {
        guard !label.isHidden else {
            imageView.isHidden = true
            return
        }
        if label.text == "\\u{200B}" {
            let dotSize: CGFloat = imageView.image != nil ? 14 : 9
            label.layer.cornerRadius = dotSize * 0.5
            let x: CGFloat = min(width - dotSize - 1, icon.maxX - 3)
            let rect = CGRect(x: max(0, x), y: max(0, icon.minY - 2), width: dotSize, height: dotSize)
            label.frame = rect
            imageView.frame = rect
            return
        }
        let h: CGFloat = imageView.image != nil ? 22 : 19
        label.layer.cornerRadius = h * 0.5
        let textWidth: CGFloat = label.sizeThatFits(CGSize(width: CGFloat.greatestFiniteMagnitude, height: h)).width
        let w: CGFloat = min(max(h, textWidth + 10), max(h, width - 4))
        let end: CGFloat = min(width - 1, icon.midX + 12 + w / 2)
        let rect = CGRect(x: max(0, end - w), y: max(0, icon.minY - 3), width: w, height: h)
        label.frame = rect
        imageView.frame = rect
    }'''
    if tb.count(old_badge_views) != 1:
        raise ValueError('TheseusTabBar badge views anchor changed')
    tb = tb.replace(old_badge_views, new_badge_views, 1)
    old_badge_font = '            label.font = .systemFont(ofSize: 10, weight: .semibold)\n'
    new_badge_font = '            label.font = .systemFont(ofSize: 12, weight: .semibold)\n'
    if tb.count(old_badge_font) != 1:
        raise ValueError('TheseusTabBar badge font anchor changed')
    tb = tb.replace(old_badge_font, new_badge_font, 1)
    old_badge_add = '''        addSubview(ngBadgeLabel)
        captureTwin.addSubview(ngTwinBadge)'''
    new_badge_add = '''        for iv in [ngBadgeImageView, ngTwinBadgeImageView] {
            iv.contentMode = .scaleToFill
            iv.clipsToBounds = false
            iv.isHidden = true
            iv.isUserInteractionEnabled = false
            iv.isAccessibilityElement = false
        }
        addSubview(ngBadgeImageView)
        addSubview(ngBadgeLabel)
        captureTwin.addSubview(ngTwinBadgeImageView)
        captureTwin.addSubview(ngTwinBadge)'''
    if tb.count(old_badge_add) != 1:
        raise ValueError('TheseusTabBar badge add anchor changed')
    tb = tb.replace(old_badge_add, new_badge_add, 1)
    old_badge_lay1 = '        ngLayoutBadge(ngBadgeLabel, beside: iconImageView.frame, width: bounds.width)\n'
    new_badge_lay1 = '        ngLayoutBadge(ngBadgeLabel, imageView: ngBadgeImageView, beside: iconImageView.frame, width: bounds.width)\n'
    if tb.count(old_badge_lay1) != 1:
        raise ValueError('TheseusTabBar badge layout1 anchor changed')
    tb = tb.replace(old_badge_lay1, new_badge_lay1, 1)
    old_badge_lay2 = '        ngLayoutBadge(ngTwinBadge, beside: captureIconView.frame, width: captureTwin.bounds.width)\n'
    new_badge_lay2 = '        ngLayoutBadge(ngTwinBadge, imageView: ngTwinBadgeImageView, beside: captureIconView.frame, width: captureTwin.bounds.width)\n'
    if tb.count(old_badge_lay2) != 1:
        raise ValueError('TheseusTabBar badge layout2 anchor changed')
    tb = tb.replace(old_badge_lay2, new_badge_lay2, 1)
    old_badge_cfg = '''        let hasBadge = item.ngBadge?.isEmpty == false
        for label in [ngBadgeLabel, ngTwinBadge] {
            label.text = item.ngBadge
            label.backgroundColor = item.ngBadgeColor ?? .systemRed
            label.isHidden = !hasBadge
        }'''
    new_badge_cfg = '''        let hasBadge = item.ngBadge?.isEmpty == false
        let hasBadgeImg = hasBadge && item.ngBadgeImage != nil
        let isRedDot = item.ngBadge == "\\u{200B}"
        for iv in [ngBadgeImageView, ngTwinBadgeImageView] {
            iv.image = hasBadgeImg ? item.ngBadgeImage?.withRenderingMode(.alwaysOriginal) : nil
            iv.contentMode = isRedDot ? .scaleAspectFit : .scaleToFill
            iv.isHidden = !hasBadgeImg
        }
        for label in [ngBadgeLabel, ngTwinBadge] {
            label.text = item.ngBadge
            label.textColor = item.ngBadgeTextColor ?? .white
            label.backgroundColor = hasBadgeImg ? .clear : (item.ngBadgeColor ?? .systemRed)
            label.isHidden = !hasBadge
        }'''
    if tb.count(old_badge_cfg) != 1:
        raise ValueError('TheseusTabBar badge cfg anchor changed')
    tb = tb.replace(old_badge_cfg, new_badge_cfg, 1)
    old_obs = '''        NotificationCenter.default.addObserver(
            self,
            selector: #selector(theseusSettingsDidChange),
            name: TheseusSettings.settingsDidChangeNotification,
            object: nil
        )'''
    new_obs = old_obs + '''

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(i27tbHandleDidEnterBackground),
            name: UIApplication.didEnterBackgroundNotification,
            object: nil
        )'''
    if tb.count(old_obs) != 1:
        raise ValueError('TheseusTabBar notification observer anchor changed')
    tb = tb.replace(old_obs, new_obs, 1)
    old_deinit = '''    deinit {
        selectionAnimator?.cancel()'''
    new_deinit = '''    @objc private func i27tbHandleDidEnterBackground() {
        adaptPending?.cancel()
        adaptPending = nil
        adaptLink?.invalidate()
        adaptLink = nil
        lensActivityLink?.isPaused = true
        backgroundGlassView.continuousUpdate = false
        selectionView.continuousUpdate = false
        theseusView?.continuousUpdate = false
    }

''' + old_deinit
    if tb.count(old_deinit) != 1:
        raise ValueError('TheseusTabBar deinit anchor changed')
    tb = tb.replace(old_deinit, new_deinit, 1)
    result['TheseusTabBar.swift'] = tb
    return result


def align_includes(text, outputs):
    # This is an explicit filename edit, not an identifier/string substitution.
    # Shared imports retain their original relative path and bytes.
    pattern = re.compile(r'(?m)^(\s*#\s*(?:import|include)\s*")([^"\n]+)(")')
    return pattern.sub(lambda m: m[1] + ('I27TB_' + m[2] if m[2] in outputs else m[2]) + m[3], text)
