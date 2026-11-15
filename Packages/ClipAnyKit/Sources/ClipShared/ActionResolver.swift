/// Resolves a select gesture into a paste action (F-21, F-22, F-23, F-24). Pure.
///
/// | gesture | auto-paste off | auto-paste on |
/// |---|---|---|
/// | ↩ (`primary`) | copy | paste |
/// | ⌥↩ (`alternate`) | paste | copy |
/// | ⌥⇧↩ (`plain`) | paste plain | paste plain |
///
/// "Always paste without formatting" turns every paste into a plain paste
/// (F-23 AC3); a copy stays a copy.
public enum ActionResolver {
    public static func action(for gesture: SelectGesture, autoPaste: Bool, alwaysPlain: Bool) -> PasteAction {
        let action: PasteAction = switch gesture {
        case .primary: autoPaste ? .paste : .copy
        case .alternate: autoPaste ? .copy : .paste
        case .plain: .pastePlain
        }
        return alwaysPlain && action == .paste ? .pastePlain : action
    }
}
