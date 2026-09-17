---
status: accepted
---

# Use private iCloud for native link reading

The owner selected a custom native iPhone/Mac interface, accepted private iCloud synchronization with eventual delivery, and accepts obtaining paid Apple Developer membership for personal installation. Use local reading stores synchronized through the owner's private CloudKit database, avoiding a separately operated sync server and app account system while supporting offline reading decisions. Message bodies remain in Messages; only reading links, display metadata, and reading decisions synchronize.

This trades Apple ecosystem dependence and system-scheduled delivery for less service maintenance. The five-minute target applies to Mac collection rather than guaranteed phone delivery. Exact-URL identity and occurrence-bound conflicts still require focused validation; this decision does not select a persistence API or authorize an agent to purchase membership.

Use a separate developer Apple Account for membership and signing, while both devices retain the owner's personal iCloud account for reading data. This separates developer credentials and administration from the personal account; it does not change the collector's local Messages permissions or guarantee complete account-risk isolation. Apple documents that the developer and runtime iCloud accounts can differ: [CloudKit setup guidance](https://developer.apple.com/documentation/cloudkit/enabling-cloudkit-in-your-app).
