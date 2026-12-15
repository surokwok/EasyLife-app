<p align="center">
  <img src="docs/readme/banner.png" alt="EasyLife: еда, активность, вес и сон в одном месте" width="100%">
</p>

<p align="center">
  <a href="https://github.com/surokwok/EasyLife-app/releases/latest"><img src="https://img.shields.io/github/v/release/surokwok/EasyLife-app?label=%D0%B2%D0%B5%D1%80%D1%81%D0%B8%D1%8F&color=CCFF33&labelColor=1E2326" alt="Последняя версия"></a>
  <img src="https://img.shields.io/badge/Android-8.0%2B-CCFF33?labelColor=1E2326" alt="Android 8.0 и новее">
  <img src="https://img.shields.io/badge/Flutter-CCFF33?logo=flutter&logoColor=F2F4F5&labelColor=1E2326" alt="Flutter">
  <a href="LICENSE"><img src="https://img.shields.io/badge/%D0%BB%D0%B8%D1%86%D0%B5%D0%BD%D0%B7%D0%B8%D1%8F-MIT-CCFF33?labelColor=1E2326" alt="Лицензия MIT"></a>
</p>

<p align="center">Русский · <a href="README.en.md">English</a></p>

Дневник питания, активности, веса и сна для Android. Без регистрации и рекламы: всё хранится на телефоне. А ещё здесь живёт пиксельный геккон.

<p align="center"><b><a href="https://github.com/surokwok/EasyLife-app/releases/latest">⬇ Скачать APK</a></b></p>

| Питание | Календарь | Активность |
|:---:|:---:|:---:|
| <img src="docs/readme/food.png" width="250" alt="Калории, БЖУ и приёмы пищи за день"> | <img src="docs/readme/calendar.png" width="250" alt="Календарь с кольцами калорий"> | <img src="docs/readme/activity.png" width="250" alt="Шаги, калории активности и тренировка"> |
| **Вес** | **Сон** | **Статистика** |
| <img src="docs/readme/weight.png" width="250" alt="График веса и цель"> | <img src="docs/readme/sleep.png" width="250" alt="Ночи за неделю и недосып"> | <img src="docs/readme/stats.png" width="250" alt="Калории и БЖУ за неделю"> |

<p align="center"><sub>Данные на скриншотах выдуманы.</sub></p>

## Что умеет

- **Питание.** Калории и БЖУ, свои блюда, поиск в Open Food Facts, советы «Что съесть».
- **Цели.** Расчёт нормы для набора, снижения или поддержания веса.
- **Активность.** Шаги из Health Connect, тренировки из Hevy по ссылке, кардио.
- **Вес и сон.** Графики, цель по весу, сон из Health Connect.
- **Дневник фото.** Камера с «призраком» прошлого снимка.
- **ИИ по желанию.** Распознаёт еду и разбирает сон через Gemini или Claude с вашим ключом.

## Ваши данные

Хранятся на телефоне, копии лежат в «Загрузки/EasyLife» и не зашифрованы. Ключ ИИ лежит в защищённом хранилище и в копии не попадает.

В интернет уходят поиск продуктов, ссылки Hevy и то, что вы сами отправляете ИИ. Голосовой ввод может использовать сервис распознавания вашего телефона.

## Установка

1. Скачайте APK со страницы [последней версии](https://github.com/surokwok/EasyLife-app/releases/latest).
2. Откройте файл и разрешите установку из этого источника.
3. Запустите EasyLife и заполните профиль.

Что нового в каждой версии: [CHANGELOG.md](CHANGELOG.md).

<details>
<summary><b>Сборка из кода</b></summary>

Нужны Flutter и Android SDK.

```
flutter pub get
flutter build apk --release
```

Релиз подписывается отладочным ключом вашего компьютера, поэтому поверх APK с этой страницы такая сборка не встанет.

Проверка: `flutter analyze` и `flutter test`.

Выдуманные данные для эмулятора: `dart run tool/test_data.dart` (для тестов) и `dart run tool/demo_data.dart` (для скриншотов).

</details>

## Благодарности

- [Open Food Facts](https://world.openfoodfacts.org): база продуктов, лицензия [ODbL](https://opendatacommons.org/licenses/odbl/1-0/).
- [DM Sans](https://github.com/googlefonts/dm-fonts): шрифт названия, лицензия [OFL](assets/fonts/DMSans-OFL.txt).

## Лицензия

[MIT](LICENSE)
