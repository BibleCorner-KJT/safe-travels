// SPDX-FileCopyrightText: 2026 The KJT team, Knowing Jesus Today
// SPDX-License-Identifier: GPL-2.0-or-later

/// The one place where the version is written for the app itself. The number
/// in pubspec.yaml is checked against it by a test.
const appVersion = '0.15.0';

/// How the app introduces itself to the services it asks.
const appAgent = 'SafeTravels/$appVersion (+https://knowingjesus.today)';

/// The certificate every real Android file is signed with. It is public; the
/// key that belongs to it is not.
const realSigner = String.fromEnvironment('SIGNER',
    defaultValue: '059300331cb3e76c54120d0ec6581065cc7c24c6f6d75c7189de81352b77939c');
