# Changelog

## 0.2.3 beta

- Prioritize full iPhone IPA installation for restoring a Watch companion.
- Move the optional direct CoreDevice installation into an advanced section.
- Add an explicit launch request and readable FairPlay refusal diagnostic.
- Refresh the Russian and English documentation and illustrative demo.
- Preserve the existing archive and bundle ID.

Verified field result on 0.2.2: a full iPhone IPA reinstall led to automatic installation and successful launch of the Watch companion on a Series 11, after direct install had produced a FairPlay launch refusal.

Validation: 17 offline Python tests and shell syntax checks. The new Mac app requires local compilation and physical-device smoke testing.

## 0.2.2 beta

Experimental direct Apple Watch installation, component extraction and device discovery via Xcode/CoreDevice.

## 0.2.1 / 0.2.0 beta

Watch metadata inspection, companion registry diagnostic and UI fixes.
