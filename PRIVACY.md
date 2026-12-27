# Fitness Five privacy

Effective 27 December 2026 for Fitness Five 1.0.

Fitness Five runs without a Fitness Five account. It includes no advertising, analytics SDK, tracking pixel or automatic upload of your log. The optional features below have separate controls.

## On iPhone and Apple Watch

The iPhone keeps a local journal of settings, workout history, check-in measurements, listening positions, completed listens and any authorised Apple Health readings. The journal and any workout audio you import are in the app’s private support directory, which the app excludes from device backups. The journal uses iOS file protection and becomes available after the first unlock following a restart. No Fitness Five cloud service receives these records.

- **Apple Health** is off by default. If enabled and authorised, the phone can read heart rate, resting pulse, heart rate variability, sleep, cardio fitness, blood pressure and body mass. Sleep, resting pulse and heart rate variability may affect the suggested session. You can turn off reading to clear the local copies and manage permissions in Apple Health.
- **Apple Watch** is optional. A Watch workout can write to Apple Health. When paired and enabled, the devices can exchange live heart rate, workout timing and loop changes. Stopping or deleting a Fitness Five journal entry does not delete a workout from Apple Health. Health records have separate controls in Apple Health.
- **Local reminders** require notification permission. The system schedules generic prompts on the device. They omit the check name and result. Turning off reminders removes future scheduled prompts.
- **Audio** for the three Earward meditations is included. Importing workout audio copies the files you select. Sharing an Earward episode sends its public audio and metadata, including a transcript and a synthetic voice label, to the destination you choose.
- **CSV files** are written only after you choose to export. The check-in file contains measurement dates, test IDs, values and units. Workout totals include dates, activity identifiers, minutes, counts and any logged running distance. Exports exclude Apple Health readings, individual heart rates, listening history, keys and audio. A destination such as a cloud drive may sync the chosen file.

## Optional paid requests on iPhone

You can use all plans, tests, recordings and manual controls without any AI provider. The free text shortcuts run on the device.

If you configure a personal DeepSeek API key, it is stored in this device’s Keychain and available while unlocked. A paid request requires a separate confirmation each time. It sends the text shown in the confirmation, fixed instructions and request parameters directly to `api.deepseek.com` over HTTPS. The key authenticates the request. DeepSeek can associate a request with your API account and may process network information such as your IP address. Its own [privacy policy](https://cdn.deepseek.com/policies/en-US/deepseek-privacy-policy.html) and [pricing](https://api-docs.deepseek.com/quick_start/pricing/) apply.

The app never attaches your journal, recorded results, Health data, audio or previous messages. Anything you type is part of the submitted text. Leave personal information, medical details and credentials out of the message. There is no stored chat history in Fitness Five. You can remove the key in **Settings → Optional paid AI**. Deleting a key on the device does not revoke it at the provider or remove records the provider holds.

## Browser edition

The browser stores your preferences, test results, session totals and listening progress in local storage on the site’s origin. Devices and browsers do not synchronise. Someone using the same browser profile may see those records. Local storage can be read by scripts on that origin. Use a private device and a dedicated origin if you host your own copy.

The browser downloads static files, including the exercise guides and requested audio, from the site’s host. It caches the guide for offline use. Saving the recordings for offline use downloads all three to the browser’s local cache. The test timer uses spoken cues only when a local English voice is available. The browser edition has no AI requests, HealthKit access or network submission of logs.

The public site is hosted on GitHub Pages. GitHub [logs visitors’ IP addresses for security](https://docs.github.com/en/pages/getting-started-with-github-pages/what-is-github-pages#data-collection). Normal requests can reveal which files were loaded. GitHub also hosts the source, public feed and downloads. External links and the destinations you open have their own policies.

A browser JSON download contains the local journal. A CSV contains check-ins. Calendar events contain dates and a generic reminder, without scores or test names. Importing them into a calendar can share them with your calendar provider.

## Retention and deletion

Records stay local until you remove them or the device or browser clears storage. The app has no remote backup from which to restore a lost log.

- Delete individual check-ins from the history for a test. Remove a workout in Week.
- Use **Settings → Erase local data** to clear this installation’s journal. On iPhone this also removes the API key, copied workout audio and scheduled check-in reminders. In the browser it also clears the locally saved meditation cache.
- Clearing all site data in the browser also removes the offline guide. Separately delete files you exported, reminders you imported and copies you sent elsewhere. The app cannot recall them.
- To manage Apple records, use the Health app. To manage provider records, contact the provider.

This is a general fitness app for adults. Please report privacy concerns through the [public issue tracker](https://github.com/aeronauty/fitness-five/issues) using only a non-sensitive description. Never post account details, keys, medical records or personal logs in public issues.
