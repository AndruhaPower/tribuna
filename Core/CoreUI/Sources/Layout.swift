import SnapKit
import UIKit

/// Адаптивная вёрстка (D45). Макеты — под iPhone 390 pt; на iPad экраны те же, но содержимое — колонкой
/// по центру не шире `maxContentWidth`, чтобы строки и карточки не растягивались на 1366 pt.
@MainActor
public enum Layout {
    /// Глобальный признак для классов вёрстки: iPad (и iPhone-приложение на Mac) — колонка, iPhone — как в макете.
    public static let isPad = UIDevice.current.userInterfaceIdiom == .pad

    /// Ширина колонки вместе с полями 20 pt макета.
    public static let maxContentWidth: CGFloat = 720

    /// Лист поверх экрана: на iPhone — снизу, на iPad — форма по центру (pageSheet там почти во весь экран).
    public static let sheetStyle: UIModalPresentationStyle = isPad ? .formSheet : .pageSheet

    /// Отступ колонки от края экрана шириной `width`: на iPhone 0, на iPad — сколько не помещается в колонку.
    public static func columnMargin(forWidth width: CGFloat) -> CGFloat {
        isPad ? max(0, (width - maxContentWidth) / 2) : 0
    }

    /// Блок вёрстки на SnapKit — по ширине `guide` с полями `inset`, на iPad не шире колонки и по центру.
    public static func column(_ make: ConstraintMaker, in guide: ConstraintRelatableTarget, inset: CGFloat = 0) {
        make.centerX.equalTo(guide)
        if isPad {
            make.width.equalTo(guide).offset(-2 * inset).priority(.high)
            make.width.lessThanOrEqualTo(maxContentWidth - 2 * inset)
        } else {
            make.width.equalTo(guide).offset(-2 * inset)
        }
    }
}

public extension NSCollectionLayoutSection {
    /// Секция коллекции в колонке по центру (на iPhone без изменений). Звать в `sectionProvider`:
    /// он вызывается заново при смене размера (поворот, Split View), отступ пересчитывается.
    @MainActor func inColumn(_ environment: NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection {
        let margin = Layout.columnMargin(forWidth: environment.container.effectiveContentSize.width)
        guard margin > 0 else { return self }
        contentInsets.leading += margin
        contentInsets.trailing += margin
        // Подложки задают отступы от краёв секции, а не от её содержимого.
        decorationItems = decorationItems.map { item in
            item.contentInsets.leading += margin
            item.contentInsets.trailing += margin
            return item
        }
        return self
    }
}
