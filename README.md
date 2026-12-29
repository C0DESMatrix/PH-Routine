# PH Routine | iPhone practice build 0.1

This app is separate from HomeCheck. Leave HomeCheck and its GitHub repository in place. No email access or sync key is needed for practice.

## Build on Windows with GitHub Actions

1. Extract PH-Routine.zip. Create a new private GitHub repository named PH-Routine. On the empty repository page select uploading an existing file.
2. Upload the six files Routine.swift, Rules.swift, Sync.swift, Checks.txt, Icon.png and project.yml together into the root. You may include this README. Commit. No special folder structure is required.
3. Select Add file → Create new file. Type the exact path `.github/workflows/build.yml`. Open the extracted build.yml in Notepad, paste all its contents into the editor and commit. This workflow uses GitHub macOS runner minutes. Check your account allowance first.
4. Open Actions → PH Routine. The runner compiles eight classification checks before building the iPhone app. When green, download PH-Routine from Artifacts. Extract PHRoutine.ipa and install via Sideloadly with your iPhone connected over USB and auto-refresh enabled. Keep the separate PH Routine identifier. Do not replace HomeCheck. Keep both apps signed.

## Test without your schedule

- Select Open, Mid or Close. Tap Start practice. Allow notifications. The deadline clock starts after the prompt.
- Start the 30-second timer and lock the phone. Expect a standard local notification. Return to PH Routine and tap Finish check. If you wait past minute 1, the task is marked overdue.
- Allow camera access and photograph a blank surface by minute 2. Cancel once to verify that the next task stays locked. Take a new photo and choose Use Photo. Avoid people, customer data and work records. Follow workplace photography rules. The app requires capture but does not judge what the picture shows.
- Review the photo and confirm completion by minute 3. Check that the ring reads 3/3. Reset to delete the practice photo and progress. The app saves a single run across launches. There is no upload or camera roll save.
- The app uses ordinary notification sounds. Silent mode, Focus and permission settings can silence them. It does not create Clock alarms. Only the active task gets a deadline notification. Late tasks remain available.

## Connect the Monday schedule

1. In PH Routine → Settings paste the existing Google web app URL ending in /exec and the current private SYNC_KEY. Tap Save settings. The key goes into this app's Keychain. Keep credentials out of GitHub and screenshots.
2. In Shortcuts → Automation open the existing Monday 11:59 PM automation and edit its actions. Leave Sync HotSchedules first. Add Sync PH Routine immediately after it. Keep Weekly, Monday only and Run Immediately. Save. No change to the HomeCheck script or original cutoff is needed. If the editor only offers one shortcut, edit that shortcut to contain the two actions.
3. The server accepts both requests only at 11:59 PM Eastern and returns its cached result to the second caller. A failed first action may stop the automation. If that happens, use a separate Monday 11:59 PM automation for Sync PH Routine. A delay past midnight, expired app signature or offline phone can prevent import. Shortcuts uses the phone's local clock. No catch-up email searches are scheduled.
4. To test connectivity, run Sync PH Routine by itself outside the window. An error saying Only available Monday 11:59 PM Eastern is expected. Check Settings for the result. Verify times against HotSchedules after the first real run.
5. Open is 8 AM to 4 or 5 PM same day. Close is 4 or 5 PM to 12:15 AM next day. Other shifts are Mid. Classification uses Eastern time. Your existing script combines short breaks. Imported shifts show their category and link to the corresponding practice template. Real task lists have not yet been provided. No real duty alerts start automatically.

## After the test

For each shift category provide tasks in order, each deadline (clock time or minutes from shift start), timer length, and proof needed (photo or self-confirmation). Identify tasks that must repeat or run while another task is active.
