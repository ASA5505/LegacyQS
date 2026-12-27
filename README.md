# LegacyQS 1.0

Бэкпорт единой шторки Android 17 / LineageOS 24 с [LineageQS](https://github.com/MakrSas/LineageQS) на jailbreak iOS 8.4.1. Objective-C, Logos, UIKit, MobileSubstrate, rootful. Сборка через meow от sqmrak.

[GPL-3.0-only](LICENSE) · iOS 8.4.1 · armv7 / arm64

| Компактная шторка | Быстрые настройки | Редактор |
| --- | --- | --- |
| ![Компактная](docs/images/compact.png) | ![Расширенная](docs/images/expanded.png) | ![Редактор](docs/images/editor.png) |


## Установка

Скачайте `org.sasa.legacyqs_1.0_iphoneos-arm.deb` со страницы Releases. Требуются jailbreak на iOS 8.4.1, MobileSubstrate и PreferenceLoader. Установите пакет через пакетный менеджер или командой `dpkg -i` по SSH. Откройте настройки LegacyQS, включите твик и нажмите Respring.

## Сборка

На Linux с установленным meow v3.0.0:

```sh
meow setup toolchain headers
meow setup sdks --sdk 8.1
meow doctor
meow build
meow verify-macho build/LegacyQS.dylib --slices armv7,arm64 --min-ios 8.0 --signed
```

Пакет `build/org.sasa.legacyqs_1.0_iphoneos-arm.deb`. Сборка включает обе архитектуры, подписанную dylib, MobileSubstrate filter, ресурсы, PreferenceLoader bundle и утилиту `legacyqsctl`.

## Ограничения

Проверено на iPhone 4s. Сборка arm64 проверена статически. Другие модели требуют проверки на устройстве. Новые сети Wi-Fi открываются в системных настройках. Часть плиток является ярлыками настроек, интенсивность фонарика зависит от аппаратной поддержки. Индивидуальные свайпы уведомлений и перемотка медиа пока отсутствуют.

## Источники и лицензии

Код проекта распространяется по GPL-3.0-only. Лицензии сторонних компонентов сохранены в [NOTICE](NOTICE) и в каталоге resources.

- [LineageQS](https://github.com/MakrSas/LineageQS), commit `4c1c428634a06cb71343b4d9f73ef3c75904548a`, Apache-2.0. В пакете сохранены LICENSE и NOTICE. Векторный рендерер адаптирован к API iOS 8, использованы ресурсы и визуальные токены LineageQS, созданные на основе AOSP.
- Статические шрифты LegacyQS Sans на основе Roboto Flex, SIL OFL 1.1. Лицензия находится в `resources/fonts/`.
- [meow](https://github.com/sqmrak/meow) — система сборки.
- [iOS 8.1 SpringBoard headers](https://github.com/MP0w/iOS-Headers/tree/master/iOS8.1/SpringBoard) — ориентир по приватным интерфейсам.
