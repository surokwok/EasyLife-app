<p align="center">
  <img src="docs/readme/banner.png" alt="EasyLife: food, activity, weight and sleep in one place" width="100%">
</p>

<p align="center"><a href="README.md">Русский</a> · English</p>

A food, activity, weight and sleep diary for Android. No sign-up, no ads: everything stays on your phone. A pixel gecko lives here too.

**The app interface is in Russian only.**

<p align="center"><b><a href="https://github.com/surokwok/EasyLife-app/releases/latest">⬇ Download APK</a></b> (Android 8.0+)</p>

| Food | Calendar | Activity |
|:---:|:---:|:---:|
| <img src="docs/readme/food.png" width="250" alt="Calories, macros and meals of the day"> | <img src="docs/readme/calendar.png" width="250" alt="Calendar with calorie rings"> | <img src="docs/readme/activity.png" width="250" alt="Steps, active calories and a workout"> |
| **Weight** | **Sleep** | **Stats** |
| <img src="docs/readme/weight.png" width="250" alt="Weight chart and goal"> | <img src="docs/readme/sleep.png" width="250" alt="Nights of the week and sleep debt"> | <img src="docs/readme/stats.png" width="250" alt="Weekly calories and macros"> |

<p align="center"><sub>The data in the screenshots is made up.</sub></p>

- **Food:** calories and macros, your own dishes, Open Food Facts search, calorie targets for your goal.
- **Activity, weight, sleep:** steps and sleep from Health Connect, workouts from Hevy links, charts.
- **Photo diary:** a camera with a "ghost" of your previous shot.
- **Optional AI:** meal recognition and sleep review through Gemini or Claude with your own key.

Only product searches, Hevy links and what you choose to send to the AI go online. Voice input may use your phone's speech service. Backups are stored in Downloads and are not encrypted.

Build from source: `flutter pub get`, then `flutter build apk --release`.

Product data: [Open Food Facts](https://world.openfoodfacts.org) ([ODbL](https://opendatacommons.org/licenses/odbl/1-0/)). Code license: [MIT](LICENSE).
