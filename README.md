# zApp

## Ask zApp

Ask zApp answers supported questions on the device using transactions already
stored in the app. It does not send questions or transaction details to an AI
service. Answers are based on recorded alerts, which may be misclassified;
they are not verified income or expenses.

## Manual transaction records

Apply the migrations in `supabase/migrations` before using cloud sync for
manually recorded or deleted transactions. In particular,
`202609140001_add_transaction_origin_and_soft_delete.sql` adds transaction
origin, soft-delete, and account-balance metadata required for reliable sync.
Manual entries and deletion markers are saved locally first and sync when the
user is authenticated.

## Financial plans

Financial plans are stored locally on the device. Monthly income and essential
cost figures come from the user; transaction alerts remain pending until the
user confirms their direction and category for a plan. The Android notification
prompt opens that review list, and plan summaries report only confirmed entries.
Monthly totals use each transaction's date rather than its approval date;
confirmed transactions from other months remain visible in the history.
Confirmed classifications can be corrected from the plan history. Deleted
transactions can be restored from the Recently deleted list; restoring also
reinstates a prior plan confirmation and reverses the deletion's balance
adjustment.
Notification permission is requested when the first plan is created.

## Build Android release artifacts

The Play Store upload is an Android App Bundle (AAB); the APK is for direct
device testing. Release signing uses the private upload keystore described in
`android/key.properties`. Keep that file and the keystore out of source control,
and keep a secure backup because future updates must use the same upload key.
Never upload the keystore or its passwords to Play Console.

```powershell
flutter build appbundle --release `
  --dart-define=SUPABASE_URL=https://your-project.supabase.co `
  --dart-define=SUPABASE_PUBLISHABLE_KEY=your-publishable-key

flutter build apk --release `
  --dart-define=SUPABASE_URL=https://your-project.supabase.co `
  --dart-define=SUPABASE_PUBLISHABLE_KEY=your-publishable-key
```

Before publishing, complete the Play Console app-content declarations,
including the SMS permission declaration, Data safety form, privacy policy,
content rating, target audience, and store listing assets. Google reviews SMS
permission access separately; having a signed build does not guarantee approval.
