# Arabic translations for Offload.
#
# An Arabic sentence must not start with a Latin word such as "Offload" or "iPhone": the first letter
# sets the paragraph direction, and the line comes out in the wrong order. Start with an Arabic word
# ("تطبيق Offload …", "جهاز iPhone …").
# Paths read right to left, so the separator is "‹" (الصور ‹ المحذوفة مؤخرًا), and arrows between sizes are "←".
# Wording: clear, friendly Arabic that reads naturally in Saudi Arabia and the Gulf; labels stay short.
# Apple's own Arabic names are used for its features: الصور، المحذوفة مؤخرًا، الإعدادات، صور iCloud.
# Text naming the iPhone gets an iPad variation by itself ("iPhone" becomes "iPad"); put wording that
# doesn't follow that rule in IPAD below.
# Run scripts/localization/build_catalogs.py after editing to rewrite the string catalogs.


def forms(one, two, few, many, other, zero=None):
    """Arabic plural forms; "%arg" is the count."""
    return {"zero": zero or other, "one": one, "two": two, "few": few, "many": many, "other": other}


# Counted nouns.
CLIPS = forms("مقطع واحد", "مقطعان", "%arg مقاطع", "%arg مقطعًا", "%arg مقطع")
CLIPS_OBJ = forms("مقطعًا واحدًا", "مقطعين", "%arg مقاطع", "%arg مقطعًا", "%arg مقطع")
ORIGINALS = forms("المقطع الأصلي", "المقطعين الأصليين", "%arg مقاطع أصلية", "%arg مقطعًا أصليًا", "%arg مقطع أصلي")
COPIES = forms("نسخة واحدة", "نسختين", "%arg نسخ", "%arg نسخة", "%arg نسخة")
ACCOUNTS = forms("حساب واحد", "حسابين", "%arg حسابات", "%arg حسابًا", "%arg حساب")
DAYS = forms("يوم واحد", "يومين", "%arg أيام", "%arg يومًا", "%arg يوم")
# "a video that has a shrunk copy": the pronoun agrees with the count.
WITH_SHRUNK_COPY = forms("مقطع واحد له نسخة مصغّرة", "مقطعان لهما نسخ مصغّرة", "%arg مقاطع لها نسخ مصغّرة",
                         "%arg مقطعًا لها نسخ مصغّرة", "%arg مقطع لها نسخ مصغّرة")
COPIES_NOM = forms("نسخة واحدة", "نسختان", "%arg نسخ", "%arg نسخة", "%arg نسخة")
EXTRA_COPIES = forms("نسخة إضافية واحدة", "نسختان إضافيتان", "%arg نسخ إضافية", "%arg نسخة إضافية", "%arg نسخة إضافية")
PHOTOS = forms("صورة واحدة", "صورتان", "%arg صور", "%arg صورة", "%arg صورة")
PHOTOS_OBJ = forms("صورة واحدة", "صورتين", "%arg صور", "%arg صورة", "%arg صورة")
LIVE_PHOTOS = forms("صورة حية واحدة", "صورتين حيتين", "%arg صور حية", "%arg صورة حية", "%arg صورة حية")
ITEMS = forms("عنصر واحد", "عنصران", "%arg عناصر", "%arg عنصرًا", "%arg عنصر")
ITEMS_OBJ = forms("عنصر واحد", "عنصرين", "%arg عناصر", "%arg عنصرًا", "%arg عنصر")
FILES_NOM = forms("ملف واحد", "ملفان", "%arg ملفات", "%arg ملفًا", "%arg ملف")
FILES = forms("ملف واحد", "ملفين", "%arg ملفات", "%arg ملفًا", "%arg ملف")
SECONDS = forms("ثانية واحدة", "ثانيتين", "%arg ثوانٍ", "%arg ثانية", "%arg ثانية")


def en(one, other):
    return {"one": one, "other": other}


def single(en_one, en_other, ar_forms, ar_format="%#@n@", en_format="%#@n@", arg=1):
    """A plural whose only counted phrase is argument `arg`."""
    return {"en": (en_format, {"n": (arg, en(en_one, en_other))}),
            "ar": (ar_format, {"n": (arg, ar_forms)})}


STRINGS = {
    # Formats
    "%@ copy": "نسخة %@",
    "%@ copy, %@": "نسخة %1$@، %2$@",
    "%@ free": "%@ متاحة",
    "%@ free in total. Sign-in tokens stay on this iPhone only; they are never synced or sent to us.":
        "المساحة المتاحة كلها %@. رموز تسجيل الدخول تبقى على هذا الـ iPhone فقط، ولا تُزامن ولا تُرسل إلينا أبدًا.",
    "%@ free of %@": "%1$@ متاحة من %2$@",
    "%@ in videos": "%@ في الفيديوهات",
    "%@ in videos can be freed": "يمكن تحرير %@ من الفيديوهات",
    "%@ isn't configured yet. Add its client ID to Secrets.xcconfig (see docs/SETUP.md).":
        "خدمة %@ غير مُعدّة بعد. أضف معرّف العميل الخاص بها إلى Secrets.xcconfig (راجع docs/SETUP.md).",
    "%@ needs to be reconnected.": "يلزم إعادة ربط %@.",
    "%@ of %@ used": "مستخدم %1$@ من %2$@",
    "%@ only shares free space with apps that can read all your files. Offload can only see its own folder.":
        "خدمة %@ لا تُظهر المساحة المتاحة إلا للتطبيقات التي تقرأ كل ملفاتك. تطبيق Offload لا يرى إلا مجلده الخاص.",
    "%@ used by Offload": "%@ يستخدمها Offload",
    "%@ → %@": "%1$@ ← %2$@",
    "%@, %@ → %@": "%1$@، %2$@ ← %3$@",
    "%@ → about %@": "%1$@ ← حوالي %2$@",
    "%@, with %@": "%1$@، بـ%2$@",
    "%@G": "%@ غ",
    "%lld GB": "%lld غ.ب",
    "%lld MB": "%lld م.ب",
    "%lld of %lld · %@ of %@": "%1$lld من %2$lld · %3$@ من %4$@",
    "%lld of %lld · saved %@ so far": "%1$lld من %2$lld · تم توفير %3$@ حتى الآن",
    "Keychain error %d.": "خطأ في سلسلة المفاتيح %d.",
    "Server error %lld: %@": "خطأ في الخادم %1$lld: %2$@",
    "pCloud error %lld": "خطأ من pCloud رقم %lld",
    "Move %lld · %@": "نقل %1$lld · %2$@",
    "Copy %lld · %@": "نسخ %1$lld · %2$@",
    "On iPhone": "على iPhone",
    "No Videos Only in iCloud": "لا توجد فيديوهات في iCloud فقط",
    "Videos stored only in iCloud Photos, not on this iPhone, appear here. You can copy them to another cloud without deleting them.":
        "تظهر هنا الفيديوهات المحفوظة في صور iCloud فقط وليست على هذا الـ iPhone. يمكنك نسخها إلى سحابة أخرى دون حذفها.",
    "Shrinking %lld of %lld": "جارٍ تصغير %1$lld من %2$lld",
    "Moving · %lld": "قيد النقل · %lld",
    "Preview a %lld-Second Clip": "معاينة مقطع مدته %lld ثوانٍ",
    "Shrinking a %lld-second clip": "جارٍ تصغير مقطع مدته %lld ثوانٍ",
    "videos · %@": "فيديو · %@",
    "of %@": "من %@",
    "over %lld GB": "أكبر من %lld غ.ب",
    "over %lld MB": "أكبر من %lld م.ب",

    # Shortcuts (App Intents)
    "0 for any age.": "صفر لأي عمر.",
    "0 for any size.": "صفر لأي حجم.",
    "0 for no limit.": "صفر بلا حد.",
    "At Most": "بحد أقصى",
    "Larger Than (MB)": "أكبر من (م.ب)",
    "Older Than (Days)": "أقدم من (أيام)",
    "Estimate Shrink Saving": "تقدير التوفير بالتصغير",
    "Estimate saving with ${preset}": "تقدير التوفير بـ${preset}",
    "Shrink videos with ${preset}": "تصغير الفيديوهات بـ${preset}",
    "How much would ${applicationName} save by shrinking": "كم يوفر ${applicationName} بالتصغير",
    "Shrink my large videos in ${applicationName}": "صغّر فيديوهاتي الكبيرة في ${applicationName}",
    "Opens Offload with your large videos selected for shrinking, largest saving first.":
        "يفتح Offload مع تحديد فيديوهاتك الكبيرة للتصغير، الأكثر توفيرًا أولًا.",
    "Returns how many bytes shrinking your large videos would save, picked the same way as Shrink Videos.":
        "يعطي عدد البايتات التي يوفرها تصغير فيديوهاتك الكبيرة، مختارة بنفس طريقة «تصغير الفيديوهات».",
    "None of your videos would get much smaller.": "لن يصغر أي من فيديوهاتك كثيرًا.",
    "Same resolution": "نفس الدقة",
    "Up to 1080p": "حتى 1080p",

    # Cloud plans
    "15 GB free (shared with Gmail and Google Photos)": "١٥ غ.ب مجانًا، مشتركة مع Gmail وصور Google",
    "2 GB free with Dropbox Basic": "٢ غ.ب مجانًا مع Dropbox Basic",
    "5 GB free with a Microsoft account": "٥ غ.ب مجانًا مع حساب Microsoft",
    "Up to 10 GB free with pCloud": "حتى ١٠ غ.ب مجانًا مع pCloud",

    # A
    "A video is only deleted after the cloud copy is verified.": "لا يُحذف أي فيديو إلا بعد التحقق من نسخته في السحابة.",
    "Accounts": "الحسابات",
    "Add a Cloud Account": "إضافة حساب سحابي",
    "All": "الكل",
    "All Clouds": "كل السحابات",
    "Allow Photos Access": "السماح بالوصول إلى الصور",
    "Already efficient: a smaller copy would save too little.": "حجمه مناسب أصلًا: النسخة الأصغر لن توفر إلا القليل.",
    "Already shrunk copies, slow-motion, Cinematic and iCloud-only videos are skipped, as are videos too small to be worth it.":
        "يتم تخطي النسخ المصغّرة سابقًا وفيديوهات الحركة البطيئة والسينمائية والموجودة في iCloud فقط، وكذلك الفيديوهات الصغيرة التي لا يستحق تصغيرها.",
    "Already shrunk with High Quality. Choose Smaller to shrink it further.":
        "تم تصغيره بالجودة العالية. اختر «حجم أصغر» لتصغيره أكثر.",
    "Already shrunk, skipped": "مُصغّر سابقًا، تم تخطيه",
    "Already shrunk. Shrinking it again would lower the quality for little gain.":
        "تم تصغيره سابقًا. تصغيره مرة أخرى يقلل الجودة مقابل توفير بسيط.",
    "Already small, skipped": "صغير أصلًا، تم تخطيه",
    "Also upload the originals to %@": "ارفع الأصليات أيضًا إلى %@",
    "Analyzing": "جارٍ التحليل",
    "Any age": "أي عمر",
    "Any size": "أي حجم",
    "Anyone with this link can watch and download the video.": "أي شخص لديه هذا الرابط يمكنه مشاهدة الفيديو وتنزيله.",
    "Appearance": "المظهر",
    "Ask Siri to shrink your large videos, and find originals kept next to their smaller copies on the Storage tab.":
        "اطلب من Siri تصغير فيديوهاتك الكبيرة، وتجد الأصليات المحفوظة بجانب نسخها الأصغر في تبويب «التخزين».",
    "Ask for %@ when you open Offload. Moves keep running in the background while it's locked.":
        "يطلب %@ عند فتح Offload. يستمر النقل في الخلفية وهو مقفل.",
    "Auto-Move": "النقل التلقائي",
    "Auto-Move Rules": "قواعد النقل التلقائي",
    "Auto-move": "النقل التلقائي",
    "Automatic": "تلقائي",
    "Automation": "الأتمتة",
    "Awaiting approval: open Offload to delete the originals": "بانتظار موافقتك: افتح Offload لحذف الأصليات",

    # B
    "Back": "رجوع",
    "Biggest videos": "أكبر الفيديوهات",
    "Browse moved videos in a familiar timeline, stream them anytime, and restore any video back to Photos with its original date.":
        "تصفّح الفيديوهات المنقولة في خط زمني مألوف، وشغّلها متى شئت، وأرجع أي فيديو إلى الصور بتاريخه الأصلي.",
    "Buffering": "جارٍ التحميل",

    # C
    "Can be freed": "يمكن تحريرها",
    "Can't Play Video": "تعذّر تشغيل الفيديو",
    "Can't be read": "تعذّرت قراءته",
    "Cancel": "إلغاء",
    "Cancel Move": "إلغاء النقل",
    "Cancel This Video": "إلغاء هذا الفيديو",
    "Cancel the Move?": "إلغاء النقل؟",
    "Cancelled": "تم الإلغاء",
    "Cancelled before it was made": "أُلغي قبل إنشائها",
    "Check for Updates": "البحث عن تحديثات",
    "Check your internet connection and try again.": "تحقق من اتصالك بالإنترنت وحاول مرة أخرى.",
    "Cinematic videos aren't shrunk: the copy would lose the focus changes.":
        "لا يتم تصغير الفيديوهات السينمائية: ستفقد النسخة تغييرات التركيز.",
    "Cinematic, skipped": "سينمائي، تم تخطيه",
    "Cloud": "السحابة",
    "Cloud Library": "مكتبة السحابة",
    "Clouds": "السحابات",
    "Collapsed": "مطوي",
    "Confirm deleting the originals. The smaller copies are already in Photos.":
        "أكّد حذف الأصليات. النسخ الأصغر موجودة في الصور.",
    "Confirm deleting the uploaded videos from your iPhone.": "أكّد حذف الفيديوهات المرفوعة من جهاز iPhone.",
    "Connect a Cloud": "ربط سحابة",
    "Connect a cloud account first.": "اربط حسابًا سحابيًا أولًا.",
    "Connect a free cloud account to start moving videos.": "اربط حسابًا سحابيًا مجانيًا لتبدأ نقل الفيديوهات.",
    "Connection is slow. Still uploading…": "الاتصال بطيء. الرفع مستمر…",
    "Continue": "متابعة",
    "Copies made by Shrink. Videos only in iCloud are listed once they're on this iPhone.":
        "نسخ صنعها التصغير. الفيديوهات الموجودة في iCloud فقط تظهر عندما تصبح على هذا الـ iPhone.",
    "Copy quality": "جودة النسخة",
    "Copy to Keep": "النسخة التي تبقى",
    "Couldn't Check for Updates": "تعذّر البحث عن تحديثات",
    "Couldn't Connect": "تعذّر الربط",
    "Couldn't Remove Account": "تعذّرت إزالة الحساب",
    "Couldn't create a thumbnail.": "تعذّر إنشاء صورة مصغّرة.",
    "Couldn't read the original video file.": "تعذّرت قراءة ملف الفيديو الأصلي.",
    "Couldn't read the video. %@": "تعذّرت قراءة الفيديو. %@",
    "Couldn't write the smaller copy. %@": "تعذّرت كتابة النسخة الأصغر. %@",
    "Create Share Link": "إنشاء رابط مشاركة",
    "Create a view-only link anyone can open in a browser, without signing in.":
        "أنشئ رابط مشاهدة فقط يفتحه أي شخص في المتصفح دون تسجيل دخول.",

    # D
    "Dark": "داكن",
    "Delete": "حذف",
    "Delete This Video?": "حذف هذا الفيديو؟",
    "Delete Video": "حذف الفيديو",
    "Delete from iPhone after upload": "الحذف من iPhone بعد الرفع",
    "Delete originals after saving": "حذف الأصليات بعد الحفظ",
    "Delete the Copies Instead": "احذف النسخ بدلًا من ذلك",
    "Delete the Copy Instead": "احذف النسخة بدلًا من ذلك",
    "Delete the smaller copies?": "حذف النسخ الأصغر؟",
    "Delete the smaller copy?": "حذف النسخة الأصغر؟",
    "Deleted": "سيُحذف",
    "Deleted %@ of videos that are safe in your cloud.": "تم حذف %@ من فيديوهات محفوظة بأمان في سحابتك.",
    "Deleted the originals of your shrunk videos, %@.": "تم حذف أصليات فيديوهاتك المصغّرة، %@",
    "Deletes the video from %@ and removes it from the Library.": "يحذف الفيديو من %@ ويزيله من المكتبة.",
    "Deselect": "إلغاء التحديد",
    "Deselect all": "إلغاء تحديد الكل",
    "Destination": "الوجهة",
    "Disconnected account": "حساب غير مربوط",
    "Dismiss": "إغلاق",
    "Done": "تم",
    "Download failed": "فشل التنزيل",
    "Downloading from iCloud": "جارٍ التنزيل من iCloud",
    "Downloading from iCloud %@": "جارٍ التنزيل من iCloud ‏%@",
    "Downloading model…": "جارٍ تنزيل النموذج…",
    "Downloading…": "جارٍ التنزيل…",
    "Dropbox keeps deleted files for a while, so it can be restored on dropbox.com.":
        "خدمة Dropbox تحتفظ بالملفات المحذوفة فترة، فيمكن استرجاعه من dropbox.com.",

    # E
    "Each full-quality original is uploaded and verified first, then shrunk; the smaller copy stays in Photos and the original is deleted from your iPhone. Nothing is lost.":
        "يُرفع كل أصلي بجودته الكاملة ويُتحقق منه أولًا، ثم يُصغّر؛ تبقى النسخة الأصغر في الصور ويُحذف الأصلي من جهازك. لا يضيع شيء.",
    "Each original has the same date, length and place as a smaller copy Offload made. When there's more than one copy, the High Quality one is kept; tap another copy to keep it instead. Deleted videos stay in Recently Deleted for 30 days.":
        "لكل أصلي نفس التاريخ والمدة والمكان لنسخة أصغر صنعها Offload. إذا وُجدت أكثر من نسخة، تبقى نسخة الجودة العالية؛ اضغط على نسخة أخرى لإبقائها بدلًا منها. تبقى الفيديوهات المحذوفة في «المحذوفة مؤخرًا» ٣٠ يومًا.",
    "Each smaller copy is checked before its original is deleted. iOS will ask you to confirm once, and keeps the originals in Recently Deleted for 30 days.":
        "يتم فحص كل نسخة أصغر قبل حذف أصليها. سيطلب منك نظام iOS التأكيد مرة واحدة، ويحتفظ بالأصليات في «المحذوفة مؤخرًا» ٣٠ يومًا.",
    "Each video is checked against the cloud copy before it's deleted. iOS will ask you to confirm once, and keeps deleted videos in Recently Deleted for 30 days.":
        "تتم مطابقة كل فيديو مع نسخته في السحابة قبل حذفه. سيطلب منك نظام iOS التأكيد مرة واحدة، ويحتفظ بالفيديوهات المحذوفة في «المحذوفة مؤخرًا» ٣٠ يومًا.",
    "Enabled": "مفعّلة",
    "Expanded": "موسّع",

    # F
    "Favorite": "مفضّل",
    "Free %@": "تحرير %@",
    "Free space not shared": "المساحة المتاحة غير معروضة",
    "Free up your iPhone": "حرّر مساحة جهازك",
    "Frees Space": "يحرر مساحة",
    "Full quality in %@, smaller copy on iPhone": "الجودة الكاملة في %@، ونسخة أصغر على الجهاز",

    # G
    "Go to Clouds": "الذهاب إلى السحابات",
    "Google Drive deletes it permanently; it won't be in the trash.": "خدمة Google Drive تحذفه نهائيًا؛ لن يكون في سلة المهملات.",
    "Google account": "حساب Google",

    # H
    "HEVC at the same resolution. Looks the same on a phone or TV.": "بصيغة HEVC وبنفس الدقة. يبدو كما هو على الجوال أو التلفاز.",
    "HEVC at up to 1080p, at a lower bitrate. Best for videos you mostly watch on a phone.":
        "بصيغة HEVC حتى 1080p وبمعدل بت أقل. الأفضل للفيديوهات التي تشاهدها غالبًا على الجوال.",
    "High Quality": "جودة عالية",
    "How long the clip is when you preview a quality before shrinking. A 5-second clip is ready sooner.":
        "مدة المقطع عند معاينة الجودة قبل التصغير. مقطع الخمس ثوانٍ يجهز أسرع.",

    # I
    "If iOS stops a shrink, or Offload closes before it ends, the Storage tab lists the videos that weren't shrunk and why, and resumes them with one tap. No original is left behind without a reason.":
        "إذا أوقف نظام iOS التصغير أو أُغلق Offload قبل انتهائه، يعرض تبويب «التخزين» الفيديوهات التي لم تُصغّر وسبب ذلك، ويكمل تصغيرها بضغطة. لا يبقى أصلي دون سبب واضح.",
    "In queue": "في الانتظار",
    "In your clouds": "في سحاباتك",
    "Intelligence runs on-device": "الذكاء يعمل على الجهاز",
    "It's no longer on your iPhone, so this deletes the only copy Offload knows about.":
        "لم يعد على جهازك، لذلك هذا يحذف النسخة الوحيدة التي يعرفها Offload.",

    # K
    "Keep": "إبقاء",
    "Keep %@ (%@)": "إبقاء %1$@ (%2$@)",
    "Keep Both": "إبقاء الاثنين",
    "Keep Going": "متابعة",
    "Keep Moving": "متابعة النقل",
    "Keep a smaller copy on iPhone": "إبقاء نسخة أصغر على iPhone",
    "Keep the full-quality originals safe in your cloud while the smaller copies stay on your iPhone.":
        "احفظ الأصليات بجودتها الكاملة في سحابتك بينما تبقى النسخ الأصغر على جهازك.",
    "Keeps this copy and deletes the others": "يبقي هذه النسخة ويحذف الباقي",
    "Kept": "تبقى",

    # L
    "Landscape": "أفقي",
    "Language": "اللغة",
    "Large": "كبيرة",
    "Large videos": "الفيديوهات الكبيرة",
    "Larger than": "أكبر من",
    "Largest First": "الأكبر أولًا",
    "Last Run": "آخر تشغيل",
    "Later": "لاحقًا",
    "Length": "المدة",
    "Library": "المكتبة",
    "Light": "فاتح",
    "Limited access": "وصول محدود",
    "Loading video": "جارٍ تحميل الفيديو",
    "Loading…": "جارٍ التحميل…",
    "Longest First": "الأطول أولًا",
    "Looking through your library.": "جارٍ البحث في مكتبتك.",

    # M
    "Make smaller copies of big videos right on your iPhone, no cloud account needed. Preview the quality first, and keep the full-quality original in your cloud if you like.":
        "اصنع نسخًا أصغر من الفيديوهات الكبيرة على جهازك مباشرة، بدون حساب سحابي. عاين الجودة أولًا، واحفظ الأصلي بجودته الكاملة في سحابتك إن أردت.",
    "Make smaller copies of large videos on this iPhone and keep them in Photos.":
        "اصنع نسخًا أصغر من الفيديوهات الكبيرة على هذا الـ iPhone واحفظها في الصور.",
    "Make smaller copies of large videos right on your iPhone and keep them in Photos. Date, place and albums stay the same.":
        "اصنع نسخًا أصغر من الفيديوهات الكبيرة على جهازك مباشرة واحفظها في الصور. يبقى التاريخ والمكان والألبومات كما هي.",
    "Making a smaller copy %@": "جارٍ صنع نسخة أصغر %@",
    "Matching videos upload overnight while your iPhone is charging and online. They stay on your iPhone until you tap Free on the Storage tab, because iOS asks you to confirm deletions.":
        "تُرفع الفيديوهات المطابقة ليلًا أثناء شحن جهازك واتصاله بالإنترنت. تبقى على جهازك حتى تضغط «تحرير» في تبويب «التخزين»، لأن نظام iOS يطلب تأكيد الحذف.",
    "Mobile data is off for Offload in iOS Settings. Waiting for Wi-Fi.":
        "بيانات الجوال مقفلة لتطبيق Offload في إعدادات iOS. بانتظار Wi-Fi.",
    "Mobile data isn't reaching the internet. Retrying…": "بيانات الجوال لا تصل إلى الإنترنت. جارٍ إعادة المحاولة…",
    "Move": "نقل",
    "Move Finished": "انتهى النقل",
    "Move Now": "انقل الآن",
    "Move Progress": "تقدّم النقل",
    "Move Videos": "نقل الفيديوهات",
    "Move matching videos to your cloud, or shrink them on your iPhone, overnight while it's charging.":
        "انقل الفيديوهات المطابقة إلى سحابتك، أو صغّرها على جهازك، ليلًا أثناء الشحن.",
    "Move to": "النقل إلى",
    "Moved": "تم النقل",
    "Moving Videos": "نقل الفيديوهات",
    "Moving videos": "نقل الفيديوهات",

    # N
    "Name": "الاسم",
    "New Rule": "قاعدة جديدة",
    "Newest First": "الأحدث أولًا",
    "No Videos": "لا توجد فيديوهات",
    "No Videos in the Cloud Yet": "لا توجد فيديوهات في السحابة بعد",
    "No cloud? Shrink instead": "ما عندك سحابة؟ صغّر بدلًا من ذلك",
    "No internet connection. Waiting for Wi-Fi or mobile data.": "لا يوجد اتصال بالإنترنت. بانتظار Wi-Fi أو بيانات الجوال.",
    "No rules yet. Start from a suggestion below.": "لا توجد قواعد بعد. ابدأ من اقتراح بالأسفل.",
    "No tracking": "بدون تتبع",
    "No videos found.": "لم يتم العثور على فيديوهات.",
    "No videos match “%@”.": "لا توجد فيديوهات تطابق «%@».",
    "No videos on this iPhone match right now.": "لا توجد فيديوهات مطابقة على هذا الـ iPhone الآن.",
    "No videos on this iPhone would get much smaller. Shrunk copies, slow-motion, Cinematic and iCloud-only videos are left out.":
        "لا يوجد فيديو على هذا الـ iPhone سيصغر كثيرًا. النسخ المصغّرة وفيديوهات الحركة البطيئة والسينمائية والموجودة في iCloud فقط مستبعدة.",
    "Not Now": "ليس الآن",
    "Not all videos may fit. Ones that don't will stay on your iPhone.": "قد لا تتسع كل الفيديوهات. ما لا يتسع سيبقى على جهازك.",
    "Not enough free space in your connected clouds.": "لا توجد مساحة كافية في سحاباتك المربوطة.",
    "Not in the App Store Here": "غير متوفر في App Store هنا",
    "Not supported on this iPhone": "غير مدعوم على هذا الـ iPhone",
    "Nothing matches this filter.": "لا شيء يطابق هذا الفلتر.",
    "Nothing new to move.": "لا جديد للنقل.",
    "Nothing new to shrink.": "لا جديد للتصغير.",
    "Nothing to shrink": "لا شيء للتصغير",

    # O
    "OK": "حسنًا",
    "Off": "مقفل",
    "On": "مفعّل",
    "Offload %@ Is Available": "إصدار Offload %@ متوفر",
    "Offload %@ is the latest version.": "إصدار Offload %@ هو الأحدث.",
    "Offload closed before they were shrunk": "أُغلق Offload قبل تصغيرها",
    "Offload continued your move in the background. Open Offload to finish the rest.":
        "تابع تطبيق Offload النقل في الخلفية. افتح Offload لإكمال الباقي.",
    "Offload finished your move in the background. Open Offload to see them in your Library.":
        "أنهى تطبيق Offload النقل في الخلفية. افتح Offload لتراها في مكتبتك.",
    "Offload has no analytics, ads or third-party SDKs, and no account with Offload. Nothing is sent to the developer.":
        "تطبيق Offload بلا تحليلات ولا إعلانات ولا مكتبات طرف ثالث، ولا حساب لدى Offload. لا يُرسل شيء إلى المطوّر.",
    "Offload is Locked": "تطبيق Offload مقفل",
    "Offload isn't available in the App Store in your region yet.": "تطبيق Offload غير متوفر في App Store بمنطقتك بعد.",
    "Offload needs access to your Photos library. You can allow it in Settings.":
        "يحتاج تطبيق Offload إلى الوصول إلى مكتبة الصور. يمكنك السماح بذلك من الإعدادات.",
    "Offload only gets access to its own folder (OneDrive, Dropbox, pCloud) or files it creates (Google Drive). It can't see your other files.":
        "يصل تطبيق Offload إلى مجلده الخاص فقط في OneDrive وDropbox وpCloud، وإلى الملفات التي ينشئها فقط في Google Drive. لا يرى ملفاتك الأخرى.",
    "Offload signs out of %@ on this iPhone. Files in %@ aren't touched.":
        "يسجّل تطبيق Offload الخروج من %1$@ على هذا الـ iPhone. لا تُمس الملفات في %2$@.",
    "Offload signs out of %@ on this iPhone. Your videos stay in %@ either way. Keep them in your library to play and restore them again after reconnecting.":
        "يسجّل تطبيق Offload الخروج من %1$@ على هذا الـ iPhone. تبقى فيديوهاتك في %2$@ في كل الأحوال. أبقِها في مكتبتك لتشغيلها واسترجاعها بعد إعادة الربط.",
    "Offload uploads videos directly from your iPhone to the cloud accounts you connect. There is no Offload server, and the developer never receives your videos, photos, or account details.":
        "يرفع تطبيق Offload الفيديوهات من جهازك مباشرة إلى الحسابات السحابية التي تربطها. لا يوجد خادم لتطبيق Offload، ولا يستلم المطوّر فيديوهاتك أو صورك أو بيانات حساباتك أبدًا.",
    "Old screen recordings": "تسجيلات الشاشة القديمة",
    "Older than": "أقدم من",
    "Oldest First": "الأقدم أولًا",
    "On OneDrive, Dropbox and pCloud the app can only use its own app folder. On Google Drive it can only see files it created.":
        "في OneDrive وDropbox وpCloud يستخدم التطبيق مجلده الخاص فقط. وفي Google Drive لا يرى إلا الملفات التي أنشأها.",
    "On-Device Intelligence": "الذكاء على الجهاز",
    "One more step to free the space": "خطوة أخيرة لتحرير المساحة",
    "OneDrive keeps it in its recycle bin for a while.": "خدمة OneDrive تحتفظ به في سلة المحذوفات فترة.",
    "Only screen recordings": "تسجيلات الشاشة فقط",
    "Only the videos in this list. Videos you add later still wait for Wi-Fi.":
        "الفيديوهات في هذه القائمة فقط. ما تضيفه لاحقًا ينتظر Wi-Fi.",
    "Open Offload to finish": "افتح Offload للإكمال",
    "Open Offload when you're back online to finish uploading.": "افتح Offload عند عودة الاتصال لإكمال الرفع.",
    "Open Offload when you're on Wi-Fi to finish uploading.": "افتح Offload عند اتصالك بشبكة Wi-Fi لإكمال الرفع.",
    "Open Photos": "فتح الصور",
    "Open Settings": "فتح الإعدادات",
    "Open iOS Settings": "فتح إعدادات iOS",
    "Opens Offload in iPhone Settings. Tap Language there to pick English or Arabic.":
        "يفتح صفحة Offload في إعدادات iPhone. اضغط «اللغة» هناك لاختيار الإنجليزية أو العربية.",
    "Opens iOS Settings": "يفتح إعدادات iOS",
    "Opens in Safari": "يفتح في Safari",
    "Opens the Clouds tab": "يفتح تبويب «السحابات»",
    "Opens the Videos tab": "يفتح تبويب «الفيديوهات»",
    "Options for %@": "خيارات %@",
    "Original": "الأصلي",
    "Original and its smaller copies": "الأصلي ونسخه الأصغر",
    "Original on the left, %@ on the right. Pinch to zoom in on both; double-tap to reset.":
        "الأصلي على اليسار، و%@ على اليمين. قرّب بإصبعين للتكبير في الاثنين؛ اضغط مرتين للإعادة.",
    "Original on top, %@ below. Pinch to zoom in on both; double-tap to reset.":
        "الأصلي في الأعلى، و%@ في الأسفل. قرّب بإصبعين للتكبير في الاثنين؛ اضغط مرتين للإعادة.",
    "Original video": "الفيديو الأصلي",
    "Original · %@": "الأصلي · %@",
    "Originals with Copies": "الأصليات ونسخها",
    "Originals with smaller copies": "أصليات لها نسخ أصغر",
    "Over 1 Year": "أقدم من سنة",
    "Overnight Shrink": "التصغير الليلي",

    # P
    "Passcode": "رمز الدخول",
    "Pause in Low Power Mode": "إيقاف مؤقت في وضع الطاقة المنخفضة",
    "Paused while Low Power Mode is on.": "متوقف مؤقتًا أثناء وضع الطاقة المنخفضة.",
    "Paused while your iPhone cools down.": "متوقف مؤقتًا حتى يبرد جهازك.",
    "Paused: battery below %@. Plug in to continue.": "متوقف مؤقتًا: البطارية أقل من %@. صِل الشاحن للمتابعة.",
    "pCloud keeps deleted files in its Trash for a while, so it can be restored on pcloud.com.":
        "خدمة pCloud تحتفظ بالملفات المحذوفة في سلة المهملات فترة، فيمكن استرجاعه من pcloud.com.",
    "Phone Videos": "فيديوهات الجهاز",
    "Photos access is off. You can turn it on in Settings › Apps › Offload › Photos.":
        "الوصول إلى الصور مقفل. يمكنك تفعيله من الإعدادات ‹ التطبيقات ‹ Offload ‹ الصور.",
    "Pick up where Shrink stopped": "أكمل من حيث توقف التصغير",
    "Place": "المكان",
    "Play": "تشغيل",
    "Portrait": "عمودي",
    "Preparing": "جارٍ التجهيز",
    "Preview": "معاينة",
    "Preview Clip": "مقطع المعاينة",
    "Preview with %@": "معاينة بـ%@",
    "Previews the video that saves the most. Touch and hold a video below to preview it instead.":
        "يعاين الفيديو الأكثر توفيرًا. المس مطولًا فيديو بالأسفل لمعاينته بدلًا منه.",
    "Privacy": "الخصوصية",

    # Q
    "Quality": "الجودة",

    # R
    "Rate Offload": "قيّم Offload",
    "Read the full privacy policy": "اقرأ سياسة الخصوصية كاملة",
    "Ready to free": "جاهز للتحرير",
    "Ready when you are": "جاهز حين تكون جاهزًا",
    "Rebuild Library from Clouds": "إعادة بناء المكتبة من السحابات",
    "Reconnect": "إعادة الربط",
    "Reconnect %@ to play": "أعد ربط %@ للتشغيل",
    "Remove": "إزالة",
    "Remove %@ Account?": "إزالة حساب %@؟",
    "Remove Account": "إزالة الحساب",
    "Remove Account and Videos from Library": "إزالة الحساب وفيديوهاته من المكتبة",
    "Require %@": "طلب %@",
    "Resolution": "الدقة",
    "Restore and Keep Cloud Copy": "استرجاع مع إبقاء نسخة السحابة",
    "Restore and Remove from Cloud": "استرجاع مع الحذف من السحابة",
    "Restore to Photos": "استرجاع إلى الصور",
    "Restored to Photos": "تم الاسترجاع إلى الصور",
    "Restoring saves the original file back to Photos at its original date and place, and replaces the smaller copy (iOS asks to confirm deleting it).":
        "الاسترجاع يحفظ الملف الأصلي في الصور بتاريخه ومكانه الأصليين، ويستبدل النسخة الأصغر (يطلب iOS تأكيد حذفها).",
    "Restoring saves the original file back to Photos at its original date and place.":
        "الاسترجاع يحفظ الملف الأصلي في الصور بتاريخه ومكانه الأصليين.",
    "Resume Shrinking": "متابعة التصغير",
    "Review": "مراجعة",
    "Rules": "القواعد",

    # S
    "Save": "حفظ",
    "Saved %@ so far": "تم توفير %@ حتى الآن",
    "Saves %@": "يوفر %@",
    "Saves about %@": "يوفر حوالي %@",
    "Saving to Photos": "جارٍ الحفظ في الصور",
    "Saving to Photos…": "جارٍ الحفظ في الصور…",
    "Scanning videos…": "جارٍ فحص الفيديوهات…",
    "Scanning…": "جارٍ الفحص…",
    "Scene labels, titles and search use Apple's on-device Vision and Apple Intelligence models. Place names are looked up with Apple Maps.":
        "تسميات المشاهد والعناوين والبحث تستخدم نماذج Vision وApple Intelligence على الجهاز. أسماء الأماكن تُجلب من خرائط Apple.",
    "Screen Recordings": "تسجيلات الشاشة",
    "Screen recording": "تسجيل شاشة",
    "Screen recordings": "تسجيلات الشاشة",
    "Search titles and places": "ابحث في العناوين والأماكن",
    "Search “beach”, “dog” or a date": "ابحث عن «بحر» أو «قطة» أو تاريخ",
    "Security": "الأمان",
    "See all videos": "عرض كل الفيديوهات",
    "See free space on your iPhone and how much moving videos can free.":
        "اعرف المساحة المتاحة على جهازك وكم يحرر نقل الفيديوهات.",
    "See which videos take the most space, then move them to free cloud storage you already have, like Google Drive and OneDrive.":
        "اعرف أي الفيديوهات تأخذ أكبر مساحة، ثم انقلها إلى مساحة سحابية مجانية عندك أصلًا، مثل Google Drive وOneDrive.",
    "Select": "تحديد",
    "Select all": "تحديد الكل",
    "Send Feedback": "إرسال ملاحظات",
    "Set a passcode in the Settings app to lock Offload.": "عيّن رمز دخول في تطبيق الإعدادات لقفل Offload.",
    "Settings": "الإعدادات",
    "Share": "مشاركة",
    "Share Link": "رابط المشاركة",
    "Shortcuts and tidy-ups": "الاختصارات والترتيب",
    "Shows move progress": "يعرض تقدّم النقل",
    "Shows one clip above the other": "يعرض مقطعًا فوق الآخر",
    "Shows the two clips side by side": "يعرض المقطعين جنبًا إلى جنب",
    "Shrink": "تصغير",
    "Shrink Finished": "انتهى التصغير",
    "Shrink Overnight": "التصغير ليلًا",
    "Shrink Quality": "جودة التصغير",
    "Shrink Videos": "تصغير الفيديوهات",
    "Shrink didn't finish": "لم يكتمل التصغير",
    "Shrink finished": "انتهى التصغير",
    "Shrink large videos": "صغّر الفيديوهات الكبيرة",
    "Shrink overnight": "التصغير ليلًا",
    "Shrinking %@": "جارٍ التصغير %@",
    "Shrinking Videos": "جارٍ تصغير الفيديوهات",
    "Shrinking happens on this iPhone. Date, place, favorites and albums are kept, and smaller copies get a dot in your video list. Estimates get more accurate as you shrink.":
        "يتم التصغير على هذا الـ iPhone. يبقى التاريخ والمكان والمفضلة والألبومات، وتظهر النسخ الأصغر بنقطة في قائمة الفيديوهات. التقديرات تصير أدق كلما صغّرت أكثر.",
    "Shrinking happens on this iPhone. Date, place, favorites and albums are kept, and smaller copies get a dot in your video list. The estimate is adjusted from your past shrinks.":
        "يتم التصغير على هذا الـ iPhone. يبقى التاريخ والمكان والمفضلة والألبومات، وتظهر النسخ الأصغر بنقطة في قائمة الفيديوهات. التقدير معدّل بناءً على تصغيراتك السابقة.",
    "Shrinking is done. Open Offload and approve deleting the originals to free %@.":
        "انتهى التصغير. افتح Offload ووافق على حذف الأصليات لتحرير %@",
    "Shrinking is fastest with Offload open. Keep your iPhone plugged in for long videos.":
        "التصغير أسرع وتطبيق Offload مفتوح. أبقِ جهازك على الشاحن للفيديوهات الطويلة.",
    "Shrunk": "مُصغّرة",
    "Shrunk overnight": "صُغّرت ليلًا",
    "Shrunk with %@": "مُصغّر بـ%@",
    "Side by Side": "جنبًا إلى جنب",
    "Sign in to iCloud in Settings so your cloud library is backed up and appears on your other devices. Until then it's saved on this iPhone and in each cloud account.":
        "سجّل الدخول إلى iCloud من الإعدادات ليُنسخ احتياطيًا مكتبتك السحابية وتظهر على أجهزتك الأخرى. حتى ذلك الحين تُحفظ على هذا الـ iPhone وفي كل حساب سحابي.",
    "Sign-in didn't return an authorization code.": "لم يُرجع تسجيل الدخول رمز التفويض.",
    "Sign-in failed: %@": "فشل تسجيل الدخول: %@",
    "Sign-in response didn't match the request. Please try again.": "رد تسجيل الدخول لا يطابق الطلب. حاول مرة أخرى.",
    "Sign-in stays on your iPhone": "تسجيل الدخول يبقى على جهازك",
    "Sign-in tokens are stored in this iPhone's Keychain, marked “this device only”. They are not synced to iCloud, not included in backups, and never leave the device. Disconnecting an account deletes them.":
        "تُحفظ رموز تسجيل الدخول في سلسلة مفاتيح هذا الـ iPhone بعلامة «هذا الجهاز فقط». لا تُزامن مع iCloud ولا تدخل في النسخ الاحتياطية ولا تغادر الجهاز أبدًا. فصل الحساب يحذفها.",
    "Size": "الحجم",
    "Skip favorites": "تخطي المفضلة",
    "Skipped: waiting for Wi-Fi.": "تم التخطي: بانتظار Wi-Fi.",
    "Slow-motion videos aren't shrunk yet: the copy would lose the slow-motion effect.":
        "لا يتم تصغير فيديوهات الحركة البطيئة حاليًا: ستفقد النسخة تأثير الحركة البطيئة.",
    "Slow-motion, skipped": "حركة بطيئة، تم تخطيه",
    "Smaller": "حجم أصغر",
    "Smaller HEVC copies stay in Photos, made on this iPhone. No cloud account needed.":
        "نسخ أصغر بصيغة HEVC تبقى في الصور، تُصنع على هذا الـ iPhone. بدون حساب سحابي.",
    "Smaller copies already saved stay in Photos.": "النسخ الأصغر المحفوظة تبقى في الصور.",
    "Smaller copies are in Photos. Open Offload to free %@.": "النسخ الأصغر في الصور. افتح Offload لتحرير %@",
    "Smaller copies are marked with a dot in your video list.": "النسخ الأصغر عليها نقطة في قائمة الفيديوهات.",
    "Smallest First": "الأصغر أولًا",
    "Smart titles and search": "عناوين ذكية وبحث",
    "Some videos weren't shrunk": "بعض الفيديوهات لم تُصغّر",
    "Sort": "الترتيب",
    "Starting…": "جارٍ البدء…",
    "Still yours to watch": "تبقى لك لتشاهدها",
    "Stop": "إيقاف",
    "Stop Sharing": "إيقاف المشاركة",
    "Stop Shrinking": "إيقاف التصغير",
    "Stop Shrinking?": "إيقاف التصغير؟",
    "Stopped before it was shrunk": "توقف قبل تصغيره",
    "Stopped before the first video finished.": "توقف قبل انتهاء أول فيديو.",
    "Storage": "التخزين",
    "Stored in": "محفوظ في",
    "Streaming failed": "فشل البث",
    "Streaming from iCloud…": "جارٍ البث من iCloud…",
    "Suggestions": "اقتراحات",
    "Swipe left on a video to cancel just that one.": "اسحب فيديو لإلغائه وحده.",
    "System": "النظام",
    "System follows your iPhone's Light or Dark setting.": "خيار «النظام» يتبع إعداد المظهر الفاتح أو الداكن في جهازك.",

    # T
    "Tap a video to see the move progress.": "اضغط على فيديو لترى تقدّم نقله.",
    "Terms of Service": "شروط الخدمة",
    "The cloud copy couldn't be verified, so the original was kept on your iPhone.":
        "تعذّر التحقق من نسخة السحابة، لذلك بقي الأصلي على جهازك.",
    "The cloud didn't provide a playable link.": "لم توفر السحابة رابطًا قابلًا للتشغيل.",
    "The copy on your iPhone isn't affected.": "النسخة على جهازك لن تتأثر.",
    "The full-quality original goes to your cloud and a smaller HEVC copy stays in Photos in its place. Each original is deleted only after its upload is verified and its copy is saved; iOS asks you to confirm once.":
        "يذهب الأصلي بجودته الكاملة إلى سحابتك وتبقى نسخة أصغر بصيغة HEVC في الصور مكانه. لا يُحذف أي أصلي إلا بعد التحقق من رفعه وحفظ نسخته؛ ويطلب iOS التأكيد مرة واحدة.",
    "The list of moved videos (titles, dates, sizes, small thumbnails) is kept in your private iCloud database, which only you can access, plus a copy in each cloud account.":
        "قائمة الفيديوهات المنقولة (العناوين والتواريخ والأحجام والصور المصغّرة) محفوظة في قاعدة بياناتك الخاصة في iCloud التي لا يصل إليها غيرك، مع نسخة في كل حساب سحابي.",
    "The new copy wasn't smaller, so the original was kept.": "النسخة الجديدة لم تكن أصغر، لذلك بقي الأصلي.",
    "The original stays and keeps using its full space.": "يبقى الأصلي ويستمر في استخدام مساحته كاملة.",
    "The originals were kept next to the smaller copies. Delete them from Originals with Smaller Copies on the Storage tab to free %@.":
        "بقيت الأصليات بجانب النسخ الأصغر. احذفها من «أصليات لها نسخ أصغر» في تبويب «التخزين» لتحرير %@",
    "The server sent an unexpected response.": "أرسل الخادم ردًا غير متوقع.",
    "The smaller copies are added next to the originals. No space is freed until you delete the originals yourself.":
        "تُضاف النسخ الأصغر بجانب الأصليات. لا تتحرر أي مساحة حتى تحذف الأصليات بنفسك.",
    "The smaller copies are in Photos, but the originals weren't deleted because deletion wasn't confirmed. Delete them from Originals with Smaller Copies on the Storage tab to free %@.":
        "النسخ الأصغر في الصور، لكن الأصليات لم تُحذف لأن الحذف لم يُؤكَّد. احذفها من «أصليات لها نسخ أصغر» في تبويب «التخزين» لتحرير %@",
    "The smaller copy didn't check out, so the original was kept.": "النسخة الأصغر لم تجتز الفحص، لذلك بقي الأصلي.",
    "The upload didn't finish. It will be retried.": "لم يكتمل الرفع. ستتم إعادة المحاولة.",
    "The videos are safe in your cloud, but weren't deleted from your iPhone because deletion wasn't confirmed.":
        "الفيديوهات محفوظة بأمان في سحابتك، لكنها لم تُحذف من جهازك لأن الحذف لم يُؤكَّد.",
    "The videos stay in the queue and upload as soon as you're on Wi-Fi.": "تبقى الفيديوهات في الانتظار وتُرفع حال اتصالك بشبكة Wi-Fi.",
    "These videos are already shrunk or efficient, or can't be shrunk yet.":
        "هذه الفيديوهات مصغّرة أو حجمها مناسب أصلًا، أو لا يمكن تصغيرها حاليًا.",
    "They're safe in your cloud. Open Offload to free %@ on your iPhone.":
        "إنها محفوظة بأمان في سحابتك. افتح Offload لتحرير %@ على جهازك.",
    "This iPhone can't encode this video in HEVC.": "هذا الـ iPhone لا يستطيع ترميز هذا الفيديو بصيغة HEVC.",
    "This video can't be read.": "تعذّرت قراءة هذا الفيديو.",
    "This video couldn't be played.": "تعذّر تشغيل هذا الفيديو.",
    "This video has no picture to re-encode.": "هذا الفيديو ليس فيه صورة لإعادة ترميزها.",
    "This video is no longer in your Photos library.": "هذا الفيديو لم يعد في مكتبة الصور.",
    "Titles and search run entirely on your iPhone with Apple Intelligence. Nothing is sent to a server.":
        "العناوين والبحث تعمل بالكامل على جهازك بواسطة Apple Intelligence. لا يُرسل شيء إلى أي خادم.",
    "To free the space now, empty Photos › Recently Deleted.": "لتحرير المساحة الآن، أفرغ الصور ‹ المحذوفة مؤخرًا.",
    "Top and Bottom": "أعلى وأسفل",
    "Total size": "الحجم الكلي",
    "Try Again": "إعادة المحاولة",
    "Try “beach videos from last summer”": "جرّب «فيديوهات البحر من الصيف الماضي»",
    "Turn off %@ for Offload": "إيقاف %@ لتطبيق Offload",
    "Turn on %@ for Offload": "تفعيل %@ لتطبيق Offload",
    "Turn on Apple Intelligence in Settings": "فعّل Apple Intelligence من الإعدادات",
    "Turn on Overnight Shrink in Settings and Offload shrinks matching videos while your iPhone charges. Free the space with one tap in the morning.":
        "فعّل «التصغير الليلي» من الإعدادات وسيصغّر Offload الفيديوهات المطابقة أثناء شحن جهازك. حرّر المساحة بضغطة في الصباح.",
    "Turn the video preview to landscape with one tap. Your video list also updates by itself when Photos changes.":
        "اقلب معاينة الفيديو إلى الوضع الأفقي بضغطة. وقائمة فيديوهاتك تتحدث تلقائيًا عند تغيّر الصور.",
    "Turns the preview sideways": "يقلب المعاينة أفقيًا",
    "Turns the preview upright": "يعيد المعاينة عمودية",
    "Turns the video sideways to fill the screen": "يقلب الفيديو أفقيًا ليملأ الشاشة",
    "Turns the video upright": "يعيد الفيديو عموديًا",

    # U
    "Unavailable": "غير متوفر",
    "Undated": "بدون تاريخ",
    "Unknown error": "خطأ غير معروف",
    "Unlock Offload": "فتح قفل Offload",
    "Unlock with %@": "فتح القفل بـ%@",
    "Update": "تحديث",
    "Upload These with Mobile Data": "ارفع هذه ببيانات الجوال",
    "Upload on Wi-Fi only": "الرفع عبر Wi-Fi فقط",
    "Upload on Wi-Fi only is on. Connect to Wi-Fi, or turn it off in Settings to upload over cellular.":
        "خيار «الرفع عبر Wi-Fi فقط» مفعّل. اتصل بشبكة Wi-Fi، أو أوقفه من الإعدادات للرفع ببيانات الجوال.",
    "Uploaded · kept on phone": "تم الرفع · بقي على الجهاز",
    "Uploaded. No smaller copy (%@), so the original was kept.": "تم الرفع. لا توجد نسخة أصغر (%@)، لذلك بقي الأصلي.",
    "Uploading %@": "جارٍ الرفع %@",
    "Copying from iCloud %@": "جارٍ النسخ من iCloud ‏%@",
    "Copy videos from iCloud": "انسخ الفيديوهات من iCloud",
    "Videos stored only in iCloud Photos now have their own list on the Videos tab. Copy them to your other cloud as an archive; nothing is deleted from Photos or iCloud.":
        "أصبح للفيديوهات المحفوظة في صور iCloud فقط قائمة خاصة في تبويب الفيديوهات. انسخها إلى سحابتك الأخرى كأرشيف، ولن يُحذف شيء من الصور أو iCloud.",
    "In iCloud": "في iCloud",
    "Archive from iCloud": "أرشفة من iCloud",
    "Copy": "نسخ",
    "Needs up to %@ free on your iPhone to copy from iCloud.":
        "يلزم توفر مساحة تصل إلى %@ على جهاز iPhone للنسخ من iCloud.",
    "Needs up to %@ free on your iPhone temporarily.":
        "يلزم توفر مساحة تصل إلى %@ على جهاز iPhone مؤقتًا.",
    "These videos are only in iCloud Photos. They're copied to your cloud, and nothing is deleted from Photos or iCloud, so this doesn't free iCloud storage.":
        "هذه الفيديوهات موجودة في صور iCloud فقط. ستُنسخ إلى سحابتك، ولن يُحذف شيء من الصور أو iCloud، لذا لن تتحرر مساحة في iCloud.",
    "Copying from iCloud uses data twice: a download from iCloud and an upload to your cloud.":
        "النسخ من iCloud يستهلك البيانات مرتين: تنزيل من iCloud ثم رفع إلى سحابتك.",
    "Uploads use Wi-Fi only. Downloads from iCloud follow your Photos settings. You can change this in Settings.":
        "الرفع عبر Wi-Fi فقط. أما التنزيل من iCloud فيتبع إعدادات الصور. يمكنك تغيير ذلك من الإعدادات.",
    "The upload had to start again.": "اضطر الرفع إلى البدء من جديد.",
    "iCloud Photos sent a different file size than expected.": "أرسلت صور iCloud ملفًا بحجم مختلف عن المتوقع.",
    "The download from iCloud Photos stopped before it finished.": "توقف التنزيل من صور iCloud قبل أن يكتمل.",
    "Uploads use Wi-Fi only. You can change this in Settings.": "الرفع عبر Wi-Fi فقط. يمكنك تغيير ذلك من الإعدادات.",

    # V
    "Verifying": "جارٍ التحقق",
    "Version": "الإصدار",
    "Version %@": "الإصدار %@",
    "Video": "فيديو",
    "Videos": "الفيديوهات",
    "Videos already moved stay in your cloud and Library.": "الفيديوهات المنقولة تبقى في سحابتك ومكتبتك.",
    "Videos are uploaded in original quality to “Offload/Videos” in your cloud.":
        "تُرفع الفيديوهات بجودتها الأصلية إلى «Offload/Videos» في سحابتك.",
    "Videos go straight from your iPhone to your own cloud accounts. They never pass through our servers, and we can't see them.":
        "تذهب الفيديوهات من جهازك مباشرة إلى حساباتك السحابية. لا تمر أبدًا عبر خوادمنا، ولا نستطيع رؤيتها.",
    "Videos older than a year": "فيديوهات أقدم من سنة",
    "Videos will be copied to the cloud and kept on your iPhone.": "ستُنسخ الفيديوهات إلى السحابة وتبقى على جهازك.",
    "Videos you move will appear here, ready to stream, share or restore.": "الفيديوهات التي تنقلها تظهر هنا، جاهزة للبث والمشاركة والاسترجاع.",

    # W
    "Waiting": "في الانتظار",
    "Waiting for Wi-Fi. “Upload on Wi-Fi only” is on.": "بانتظار Wi-Fi. خيار «الرفع عبر Wi-Fi فقط» مفعّل.",
    "Watch sideways": "شاهد بالوضع الأفقي",
    "Welcome back!": "أهلًا بعودتك!",
    "What's New": "الجديد",
    "What's New in Offload": "الجديد في Offload",
    "When shrinking finishes on a locked iPhone, Offload tells you the originals are waiting for your approval to delete, instead of showing an error.":
        "عندما ينتهي التصغير والجهاز مقفل، يخبرك Offload أن الأصليات تنتظر موافقتك على حذفها، بدلًا من عرض خطأ.",
    "Which Videos": "أي الفيديوهات",
    "Which videos": "أي الفيديوهات",
    "While your iPhone is charging, usually at night, Offload saves smaller copies of matching videos in Photos. The originals stay until you tap Free on the Storage tab, because iOS asks you to confirm deletions.":
        "أثناء شحن جهازك، غالبًا في الليل، يحفظ Offload نسخًا أصغر من الفيديوهات المطابقة في الصور. تبقى الأصليات حتى تضغط «تحرير» في تبويب «التخزين»، لأن iOS يطلب تأكيد الحذف.",
    "Whole video: %@ → about %@": "الفيديو كاملًا: %1$@ ← حوالي %2$@",
    "Wi-Fi is connected but not reaching the internet. Retrying…": "شبكة Wi-Fi متصلة لكنها لا تصل إلى الإنترنت. جارٍ إعادة المحاولة…",

    # Y
    "You can leave the app; iOS keeps the move going and shows its progress.": "يمكنك الخروج من التطبيق؛ يواصل iOS النقل ويعرض تقدّمه.",
    "You freed %@ 🎉": "حرّرت %@ 🎉",
    "You have version %@. Update from the App Store to get the latest features and fixes.":
        "لديك الإصدار %@. حدّث من App Store لتحصل على أحدث الميزات والإصلاحات.",
    "You saved %@ 🎉": "وفّرت %@ 🎉",
    "You signed in as %@, but this account is %@. Please sign in with %@.":
        "سجّلت الدخول باسم %1$@، لكن هذا الحساب هو %2$@. سجّل الدخول بحساب %3$@.",
    "You're Up to Date": "لديك أحدث إصدار",
    "Your Cloud Accounts": "حساباتك السحابية",
    "Your cloud accounts": "حساباتك السحابية",
    "Your files, your cloud": "ملفاتك، سحابتك",
    "Your library list is in your iCloud": "قائمة مكتبتك في iCloud الخاص بك",
    "Your library list syncs through your private iCloud. A copy is also kept in each cloud account, so it can be rebuilt if needed.":
        "تتزامن قائمة مكتبتك عبر iCloud الخاص بك. ونسخة منها محفوظة في كل حساب سحابي، لإعادة بنائها عند الحاجة.",
    "Your session expired. Please reconnect the account.": "انتهت الجلسة. أعد ربط الحساب.",
    "Your videos go straight to your cloud": "فيديوهاتك تذهب مباشرة إلى سحابتك",

    # Lowercase fragments and labels
    "can be freed": "يمكن تحريرها",
    "except favorites": "ما عدا المفضلة",
    "free": "متاحة",
    "iCloud is restricted on this iPhone, so your cloud library is saved on this iPhone and in each cloud account only.":
        "خدمة iCloud مقيّدة على هذا الـ iPhone، لذلك تُحفظ مكتبتك السحابية على هذا الجهاز وفي كل حساب سحابي فقط.",
    "iCloud is temporarily unavailable. Your library will sync when it's back.":
        "خدمة iCloud غير متاحة مؤقتًا. ستتزامن مكتبتك عند عودتها.",
    "iCloud sync": "مزامنة iCloud",
    "iCloud sync is off in this build, so your cloud library is saved on this iPhone and in each cloud account only.":
        "مزامنة iCloud مقفلة في هذا الإصدار، لذلك تُحفظ مكتبتك السحابية على هذا الجهاز وفي كل حساب سحابي فقط.",
    "iOS keeps deleted videos for 30 days. To free the space now, open Photos › Collections › Recently Deleted, tap Select, then Delete All.":
        "يحتفظ نظام iOS بالفيديوهات المحذوفة ٣٠ يومًا. لتحرير المساحة الآن، افتح الصور ‹ المجموعات ‹ المحذوفة مؤخرًا، واضغط «تحديد» ثم «حذف الكل».",
    "your cloud": "سحابتك",
    # iPad (1.4.1)
    "At the top, the tabs can open as a sidebar. At the bottom, they're within reach of your thumbs.":
        "في الأعلى، يمكن فتح التبويبات كشريط جانبي. وفي الأسفل، تكون في متناول إبهاميك.",
    "Bottom": "أسفل",
    "Keep the tabs at the top, or move them to the bottom within reach of your thumbs, in Settings › Tab Bar.":
        "أبقِ التبويبات في الأعلى، أو انقلها إلى الأسفل في متناول إبهاميك، من الإعدادات ‹ شريط التبويبات.",
    "Lists and cards now sit at a comfortable width on iPad instead of stretching edge to edge, and Offload talks about your iPad, not an iPhone.":
        "القوائم والبطاقات صارت بعرض مريح على الـ iPad بدل أن تمتد من طرف لطرف، ويتحدث Offload عن الـ iPad وليس الـ iPhone.",
    "Made for the big screen": "مصمم للشاشة الكبيرة",
    "Tab Bar": "شريط التبويبات",
    "Tabs where you want them": "التبويبات في المكان الذي تريده",
    "Top": "أعلى",

    # Duplicates
    "%@ · %@ · %@": "%1$@ · %2$@ · %3$@",
    "Checking video %lld of %lld": "جارٍ فحص الفيديو %1$lld من %2$lld",
    "Checking your videos": "جارٍ فحص فيديوهاتك",
    "Comparing videos…": "جارٍ مقارنة الفيديوهات…",
    "Done. Open Offload to review them.": "تم. افتح Offload لمراجعتها.",
    "Duplicates": "المقاطع المكررة",
    "Exact copies": "نسخ مطابقة",
    "Find Duplicates": "البحث عن المكرر",
    "Find copies of the same video, including trimmed, re-saved and re-downloaded ones. Everything is checked on this device.":
        "اعثر على نسخ الفيديو نفسه، ومنها النسخ المقصوصة أو المحفوظة من جديد أو المنزّلة مرة أخرى. يتم الفحص كله على هذا الجهاز.",
    "Find duplicate videos": "اعثر على الفيديوهات المكررة",
    "Finding duplicates": "البحث عن المقاطع المكررة",
    "Keeps this video and deletes the other copies": "يُبقي هذا الفيديو ويحذف النسخ الأخرى",
    "Look alike": "متشابهة",
    "No Duplicates": "لا توجد مقاطع مكررة",
    "None of your videos look like copies of each other.": "لا يبدو أي من فيديوهاتك نسخة من فيديو آخر.",
    "Offload finds exact copies and look-alikes, like trimmed, re-saved or re-downloaded videos, and keeps the best one. Review them on the Storage tab; nothing is deleted until you confirm.":
        "يجد تطبيق Offload النسخ المطابقة والمتشابهة، مثل الفيديوهات المقصوصة أو المحفوظة من جديد أو المنزّلة مرة أخرى، ويُبقي أفضلها. راجعها في تبويب «التخزين»؛ لا يُحذف شيء قبل أن تؤكد.",
    "One video of each group is kept. The others stay in Photos › Recently Deleted for 30 days.":
        "يبقى فيديو واحد من كل مجموعة، أما البقية فتبقى في الصور ‹ المحذوفة مؤخرًا ٣٠ يومًا.",
    "Only new or edited videos are read again next time.": "في المرة القادمة تُقرأ الفيديوهات الجديدة أو المعدّلة فقط.",
    "Same length, resolution and content. The copy with the best quality is kept; tap another to keep it instead.":
        "نفس المدة والدقة والمحتوى. تبقى النسخة الأعلى جودة؛ اضغط على نسخة أخرى لإبقائها بدلًا منها.",
    "Scan Again": "إعادة الفحص",
    "Trimmed, re-saved or re-downloaded copies. Tap a thumbnail to play it and check before selecting. Deleted videos stay in Recently Deleted for 30 days.":
        "نسخ مقصوصة أو محفوظة من جديد أو منزّلة مرة أخرى. اضغط على الصورة المصغّرة لتشغيل الفيديو وتأكد قبل التحديد. تبقى الفيديوهات المحذوفة في «المحذوفة مؤخرًا» ٣٠ يومًا.",
    "Video %lld of %lld": "الفيديو %1$lld من %2$lld",
    # Settings → More from Mujassir
    "More from Mujassir": "تطبيقات أخرى من Mujassir",
    "Walk & run stats": "إحصاءات المشي والجري",
    "Offline music player": "مشغّل موسيقى بدون إنترنت",
    "Opens in the App Store": "يفتح في App Store",
    # Photos, storage details, freeing up space
    "Storage Details": "تفاصيل التخزين",
    "Free Up Space": "تحرير المساحة",
    "Waiting in Recently Deleted": "بانتظار الحذف في المحذوفة مؤخرًا",
    "About %@ you deleted with Offload still takes space. iOS frees it after 30 days, or when you empty Photos › Recently Deleted.":
        "ما حذفته من خلال Offload (حوالي %@) ما زال يأخذ مساحة. يحرّره iOS بعد 30 يومًا، أو عندما تُفرغ الصور ‹ المحذوفة مؤخرًا.",
    "Photos": "الصور",
    "Reading your photos…": "جارٍ قراءة صورك…",
    "Clean Up Photos": "تنظيف الصور",
    "More Ways to Save": "طرق أخرى للتوفير",
    "Clean Up Files": "تنظيف الملفات",
    "Large, old and duplicate files in a folder": "الملفات الكبيرة والقديمة والمكررة في مجلد",
    "Camera Settings": "إعدادات الكاميرا",
    "Recording in 1080p would save about %@ a month": "التصوير بدقة 1080p يوفّر حوالي %@ شهريًا",
    "Clear Other Apps": "تنظيف التطبيقات الأخرى",
    "Steps for WhatsApp, Telegram, Messages and more": "خطوات لواتساب وتيليجرام والرسائل وغيرها",
    "Choose a Folder": "اختيار مجلد",
    "Choose Another Folder": "اختيار مجلد آخر",
    "Duplicate Files": "الملفات المكررة",
    "Mark for Deletion": "تحديد للحذف",
    "Keep This Photo": "الاحتفاظ بهذه الصورة",
    "Folder": "المجلد",
    "Files": "الملفات",
    "Offload can only look in folders you choose. Pick Downloads, or any folder in On My iPhone or iCloud Drive. Files that are only in iCloud aren't downloaded or listed.":
        "لا يمكن لتطبيق Offload الاطلاع إلا على المجلدات التي تختارها. اختر التنزيلات، أو أي مجلد على الـ iPhone أو في iCloud Drive. لا يتم تنزيل الملفات الموجودة في iCloud فقط ولا عرضها.",
    "Comparing files…": "جارٍ مقارنة الملفات…",
    "Reading the folder…": "جارٍ قراءة المجلد…",
    "This can't be undone. Files in iCloud Drive are deleted from your other devices too.":
        "لا يمكن التراجع عن هذا. ملفات iCloud Drive تُحذف من أجهزتك الأخرى أيضًا.",
    "Nothing to Clean Up": "لا يوجد ما يحتاج إلى تنظيف",
    "No duplicate, large or old files in this folder.":
        "لا توجد ملفات مكررة أو كبيرة أو قديمة في هذا المجلد.",
    "Select Extra Copies": "تحديد النسخ الإضافية",
    "Files with exactly the same content. The oldest is kept.":
        "ملفات محتواها متطابق تمامًا. يتم الاحتفاظ بالأقدم.",
    "Over 100 MB": "أكبر من 100 ميجابايت",
    "Not Changed in a Year": "لم تتغير منذ سنة",
    "Space to free": "المساحة المطلوب تحريرها",
    "Nothing to suggest right now.": "لا توجد اقتراحات الآن.",
    "These steps free about %@.": "هذه الخطوات تحرّر حوالي %@.",
    "Everything here frees about %@.": "كل ما هنا يحرّر حوالي %@.",
    "I need": "أحتاج إلى",
    "Safest first. Sizes are estimates, and nothing is deleted until you confirm it.":
        "الأكثر أمانًا أولاً. الأحجام تقديرية، ولا يُحذف أي شيء حتى تؤكد ذلك.",
    "If you need more": "إذا احتجت إلى المزيد",
    "I Emptied It": "أفرغته",
    "See Every App's Size": "معرفة حجم كل تطبيق",
    "Open Settings › General › iPhone Storage and wait for the list.":
        "افتح الإعدادات ‹ عام ‹ تخزين iPhone وانتظر ظهور القائمة.",
    "Look for large apps with an old Last Used date.":
        "ابحث عن التطبيقات الكبيرة التي لم تستخدمها منذ مدة طويلة.",
    "Tap one, then Offload App to keep its data, or Delete App to remove everything.":
        "اضغط على أحدها، ثم اختر إزالة التطبيق مؤقتًا للاحتفاظ ببياناته، أو حذف التطبيق لإزالة كل شيء.",
    "Turn on Offload Unused Apps to let iOS do this by itself.":
        "فعّل إزالة التطبيقات غير المستخدمة ليقوم iOS بذلك تلقائيًا.",
    "Messages": "الرسائل",
    "Open Settings › General › iPhone Storage › Messages.": "افتح الإعدادات ‹ عام ‹ تخزين iPhone ‹ الرسائل.",
    "Tap Review Large Attachments, then Edit, and delete what you don't need.":
        "اضغط على مراجعة المرفقات الكبيرة، ثم تعديل، واحذف ما لا تحتاج إليه.",
    "WhatsApp": "واتساب",
    "In WhatsApp, open Settings › Storage and Data › Manage Storage.":
        "في واتساب، افتح الإعدادات ‹ التخزين والبيانات ‹ إدارة التخزين.",
    "Review items larger than 5 MB and the chats at the top of the list.":
        "راجع العناصر الأكبر من 5 ميجابايت والمحادثات في أعلى القائمة.",
    "Deleting media there also removes it from the chat.": "حذف الوسائط من هناك يزيلها من المحادثة أيضًا.",
    "Telegram": "تيليجرام",
    "In Telegram, open Settings › Data and Storage › Storage Usage.":
        "في تيليجرام، افتح الإعدادات ‹ البيانات والتخزين ‹ استخدام التخزين.",
    "Tap Clear Cache. Media stays in Telegram's cloud and downloads again when you open it.":
        "اضغط على مسح ذاكرة التخزين المؤقت. تبقى الوسائط في سحابة تيليجرام وتُنزَّل من جديد عند فتحها.",
    "Podcasts and Music": "البودكاست والموسيقى",
    "Open Settings › General › iPhone Storage and tap Podcasts or Music.":
        "افتح الإعدادات ‹ عام ‹ تخزين iPhone واضغط على البودكاست أو الموسيقى.",
    "Swipe left on downloads you've finished with.": "اسحب لليسار على التنزيلات التي انتهيت منها.",
    "Offline Maps": "الخرائط دون اتصال",
    "In Apple Maps or Google Maps, tap your picture, then Offline Maps.":
        "في خرائط Apple أو خرائط Google، اضغط على صورتك، ثم الخرائط دون اتصال.",
    "Delete the areas you no longer need.": "احذف المناطق التي لم تعد تحتاج إليها.",
    "Safari": "سفاري",
    "Open Settings › Apps › Safari.": "افتح الإعدادات ‹ التطبيقات ‹ سفاري.",
    "Tap Clear History and Website Data.": "اضغط على مسح السجل وبيانات المواقع.",
    "This signs you out of websites.": "سيؤدي هذا إلى تسجيل خروجك من المواقع.",
    "Streaming Apps": "تطبيقات البث",
    "Open the app's downloads list and remove what you've watched or no longer listen to.":
        "افتح قائمة التنزيلات في التطبيق وأزل ما شاهدته أو لم تعد تستمع إليه.",
    "Look in the app's own settings for a Clear Cache or Storage option.":
        "ابحث في إعدادات التطبيق نفسه عن خيار مسح ذاكرة التخزين المؤقت أو التخزين.",
    "iOS doesn't let Offload clear other apps, so these are steps for you to follow. Menus can differ between app versions.":
        "لا يسمح iOS لتطبيق Offload بتنظيف التطبيقات الأخرى، لذلك هذه خطوات تتبعها بنفسك. قد تختلف القوائم بين إصدارات التطبيقات.",
    "New videos each month": "الفيديوهات الجديدة كل شهر",
    "Above 1080p": "أعلى من 1080p",
    "The same in 1080p": "نفسها بدقة 1080p",
    "From videos in your library dated in the last 90 days. The 1080p size uses Apple's figure of about 60 MB a minute.":
        "من فيديوهات مكتبتك في آخر 90 يومًا. حجم 1080p محسوب وفق رقم Apple، أي حوالي 60 ميجابايت للدقيقة.",
    "Record smaller videos": "تصوير فيديوهات أصغر",
    "Open Settings › Camera › Record Video and choose 1080p HD at 30 fps. Switch back to 4K for the moments that matter.":
        "افتح الإعدادات ‹ الكاميرا ‹ تسجيل الفيديو واختر 1080p HD بمعدل 30 إطارًا في الثانية. عُد إلى 4K للحظات المهمة.",
    "In Settings › Camera › Formats, choose High Efficiency.":
        "في الإعدادات ‹ الكاميرا ‹ التنسيقات، اختر الكفاءة العالية.",
    "Anyone with this link can see and download the photo.":
        "يمكن لأي شخص لديه هذا الرابط مشاهدة الصورة وتنزيلها.",
    "Delete Photo": "حذف الصورة",
    "Deletes the photo from %@ and removes it from the Library.": "يحذف الصورة من %@ ويزيلها من المكتبة.",
    "Photo": "صورة",
    "Delete This Photo?": "حذف هذه الصورة؟",
    "Reconnect %@ to see it": "أعد ربط %@ لمشاهدتها",
    "This photo couldn't be shown.": "تعذّر عرض هذه الصورة.",
    "Months": "الأشهر",
    "Albums": "الألبومات",
    "Places": "الأماكن",
    "Only in iCloud Photos": "في صور iCloud فقط",
    "Photos and videos are measured. Apps, System and Other is what's left; iOS doesn't let apps see how big other apps are.":
        "الصور والفيديوهات محسوبة فعليًا. أما التطبيقات والنظام وغيرها فهي ما تبقى؛ لا يسمح iOS للتطبيقات بمعرفة حجم التطبيقات الأخرى.",
    "Group by": "التجميع حسب",
    "Photos and Videos": "الصور والفيديوهات",
    "Date": "التاريخ",
    "Used": "المستخدم",
    "Offload saves one reading a day. After about two weeks you'll see how fast your storage fills up.":
        "يحفظ تطبيق Offload قراءة واحدة يوميًا. بعد حوالي أسبوعين سترى سرعة امتلاء مساحة التخزين.",
    "Over Time": "مع الوقت",
    "Your storage isn't growing.": "استخدام التخزين لا يزداد.",
    "You add about %@ a month.": "تضيف حوالي %@ شهريًا.",
    "No albums with photos or videos on this iPhone.":
        "لا توجد ألبومات فيها صور أو فيديوهات على هذا الـ iPhone.",
    "No photos or videos with a place.": "لا توجد صور أو فيديوهات لها مكان.",
    "They stay in Photos › Recently Deleted for 30 days. With iCloud Photos on, they're deleted from your other devices too.":
        "تبقى في الصور ‹ المحذوفة مؤخرًا لمدة 30 يومًا. إذا كانت صور iCloud مفعّلة، تُحذف من أجهزتك الأخرى أيضًا.",
    "Any Age": "أي عمر",
    "Over 30 Days": "أقدم من 30 يومًا",
    "Nothing Here": "لا يوجد شيء هنا",
    "No photos match right now.": "لا توجد صور مطابقة الآن.",
    "Age": "العمر",
    "Filter": "تصفية",
    "Select All": "تحديد الكل",
    "Deselect All": "إلغاء تحديد الكل",
    "Photo %lld of %lld": "الصورة %1$lld من %2$lld",
    "Move to Cloud Instead": "النقل إلى السحابة بدلاً من ذلك",
    "The new photos are saved and checked first. Then iOS asks once to delete the originals, which stay in Recently Deleted for 30 days.":
        "تُحفظ الصور الجديدة ويتم التحقق منها أولاً. ثم يطلب iOS تأكيدًا واحدًا لحذف الأصول، التي تبقى في المحذوفة مؤخرًا لمدة 30 يومًا.",
    "Screenshots": "لقطات الشاشة",
    "Live Photos": "الصور الحية",
    "Large Photos": "الصور الكبيرة",
    "Saved Images": "الصور المحفوظة",
    "Blurry Photos": "الصور غير الواضحة",
    "Receipts and Documents": "الإيصالات والمستندات",
    "Move to Cloud": "النقل إلى السحابة",
    "Pick the ones you no longer need.": "اختر ما لم تعد تحتاج إليه.",
    "Keep the still photo and remove the short video around it. The still keeps its full quality, date, place and albums.":
        "احتفظ بالصورة الثابتة وأزل المقطع القصير المرافق لها. تحتفظ الصورة بجودتها الكاملة وتاريخها ومكانها وألبوماتها.",
    "RAW, very large and older-format photos, saved again as smaller HEIC copies with the same date, place and albums. RAW data and the option to undo edits are lost.":
        "صور RAW والصور الكبيرة جدًا والصور بتنسيقات قديمة، تُحفظ من جديد كنسخ HEIC أصغر بنفس التاريخ والمكان والألبومات. تُفقد بيانات RAW وإمكانية التراجع عن التعديلات.",
    "Small images without a place that don't look like they came from your camera, such as ones saved from chats or the web. Check before deleting.":
        "صور صغيرة بلا مكان ولا تبدو من كاميرتك، مثل المحفوظة من المحادثات أو الويب. راجعها قبل الحذف.",
    "Photos with little detail that also look poor overall. Check before deleting.":
        "صور قليلة التفاصيل وجودتها العامة ضعيفة. راجعها قبل الحذف.",
    "Photos taken to remember something, like receipts, labels and notes. Check before deleting.":
        "صور التُقطت لتذكّر شيء ما، مثل الإيصالات والملصقات والملاحظات. راجعها قبل الحذف.",
    "Photos are copied to your cloud in full quality and checked there before anything is deleted. Live Photos and RAW + JPEG pairs are left out, because part of them would be lost.":
        "تُنسخ الصور إلى سحابتك بالجودة الكاملة ويتم التحقق منها هناك قبل حذف أي شيء. لا تشمل الصور الحية وأزواج RAW + JPEG، لأن جزءًا منها سيُفقد.",
    "Sizes are what you'd free on this iPhone. Photos stored only in iCloud aren't listed.":
        "الأحجام هي ما ستحرّره على هذا الـ iPhone. الصور المخزنة في iCloud فقط غير مدرجة.",
    "Checking photo %lld of %lld": "جارٍ فحص الصورة %1$lld من %2$lld",
    "Check My Photos": "فحص صوري",
    "Similar Photos": "الصور المتشابهة",
    "Look Closer": "نظرة أدق",
    "Finds similar shots, blurry photos, receipts and documents. Everything is checked on this device, and only new photos are checked again.":
        "يجد اللقطات المتشابهة والصور غير الواضحة والإيصالات والمستندات. يتم كل الفحص على هذا الجهاز، ولا تُفحص لاحقًا إلا الصور الجديدة.",
    "The smaller copies are saved in Photos. The originals still take space until you delete them.":
        "النسخ الأصغر محفوظة في الصور. تظل الأصول تأخذ مساحة حتى تحذفها.",
    "These photos are safe in your cloud and verified, but still on this iPhone.":
        "هذه الصور محفوظة في سحابتك وتم التحقق منها، لكنها ما زالت على هذا الـ iPhone.",
    "Checking photos": "جارٍ فحص الصور",
    "No Similar Photos": "لا توجد صور متشابهة",
    "None of your photos look like shots of the same thing.": "لا تبدو أي من صورك لقطات للشيء نفسه.",
    "Tap photos to choose which ones to keep. Touch and hold for a closer look. For a burst, the photo shown in your library is always kept.":
        "اضغط على الصور لاختيار ما تحتفظ به. اضغط مطولاً لنظرة أقرب. في اللقطات المتتابعة، يتم دائمًا الاحتفاظ بالصورة الظاهرة في مكتبتك.",
    "Warn Me Below": "تنبيهي عند أقل من",
    "Allow notifications for Offload in iPhone Settings to get this warning.":
        "اسمح بإشعارات Offload في إعدادات iPhone لتلقي هذا التنبيه.",
    "Low Storage Warning": "تنبيه انخفاض التخزين",
    "Offload checks in the background when iOS allows it, usually about once a day, and warns you at most once a week.":
        "يفحص تطبيق Offload في الخلفية عندما يسمح iOS بذلك، عادةً مرة في اليوم تقريبًا، وينبّهك مرة واحدة في الأسبوع كحد أقصى.",
    "Confirm deleting the uploaded items from your iPhone.": "أكّد حذف العناصر المرفوعة من الـ iPhone.",
    "Cancel This Photo": "إلغاء هذه الصورة",
    "Items": "العناصر",
    "Swipe left on an item to cancel just that one.": "اسحب لليسار على عنصر لإلغائه وحده.",
    "Items already moved stay in your cloud and Library.": "العناصر التي نُقلت تبقى في سحابتك ومكتبتك.",
    "Moving Items": "جارٍ نقل العناصر",
    "The items are safe in your cloud, but weren't deleted from your iPhone because deletion wasn't confirmed.":
        "العناصر محفوظة في سحابتك، لكنها لم تُحذف من الـ iPhone لأن الحذف لم يتم تأكيده.",
    "iOS keeps deleted items for 30 days. To free the space now, open Photos › Collections › Recently Deleted, tap Select, then Delete All.":
        "يحتفظ iOS بالعناصر المحذوفة لمدة 30 يومًا. لتحرير المساحة الآن، افتح الصور ‹ المجموعات ‹ المحذوفة مؤخرًا، واضغط على تحديد، ثم حذف الكل.",
    "Not all photos may fit. Ones that don't will stay on your iPhone.":
        "قد لا تتسع المساحة لكل الصور. ما لا يتسع سيبقى على الـ iPhone.",
    "Photos are uploaded in full quality to “Offload/Photos” in your cloud.":
        "تُرفع الصور بالجودة الكاملة إلى “Offload/Photos” في سحابتك.",
    "Each photo is checked against the cloud copy before it's deleted. iOS will ask you to confirm once, and keeps deleted photos in Recently Deleted for 30 days.":
        "تتم مقارنة كل صورة بنسختها السحابية قبل حذفها. سيطلب منك iOS التأكيد مرة واحدة، ويحتفظ بالصور المحذوفة في المحذوفة مؤخرًا لمدة 30 يومًا.",
    "Photos will be copied to the cloud and kept on your iPhone.":
        "ستُنسخ الصور إلى السحابة وتبقى على الـ iPhone.",
    "Move Photos": "نقل الصور",
    "Clean up photos too": "نظّف الصور أيضًا",
    "Find old screenshots, similar shots, blurry photos and saved images. Turn Live Photos into stills, shrink large photos, or move photos to your cloud.":
        "اعثر على لقطات الشاشة القديمة واللقطات المتشابهة والصور غير الواضحة والصور المحفوظة. حوّل الصور الحية إلى صور ثابتة، أو صغّر الصور الكبيرة، أو انقل الصور إلى سحابتك.",
    "See where your space goes": "اعرف أين تذهب مساحتك",
    "Storage Details shows what videos, photos and screenshots take, by month, album and place, and how fast your storage fills up.":
        "تعرض تفاصيل التخزين ما تأخذه الفيديوهات والصور ولقطات الشاشة، حسب الشهر والألبوم والمكان، وسرعة امتلاء التخزين.",
    "A plan to free up space": "خطة لتحرير المساحة",
    "Say how much you need, and Offload lists what to do, safest first. You can also get a warning before your storage runs out.":
        "حدّد المساحة التي تحتاج إليها، وسيعرض Offload ما يمكن فعله، بدءًا بالأكثر أمانًا. ويمكنك أيضًا تلقي تنبيه قبل امتلاء التخزين.",
    "Empty Recently Deleted": "إفراغ المحذوفة مؤخرًا",
    "Delete originals that are safe in your cloud": "حذف الأصول المحفوظة في سحابتك",
    "Delete originals with smaller copies": "حذف الأصول التي لها نسخ أصغر",
    "Delete duplicate videos": "حذف الفيديوهات المكررة",
    "Shrink large photos": "تصغير الصور الكبيرة",
    "Turn Live Photos into still photos": "تحويل الصور الحية إلى صور ثابتة",
    "Review similar photos": "مراجعة الصور المتشابهة",
    "Delete old screenshots": "حذف لقطات الشاشة القديمة",
    "Move older videos to your cloud": "نقل الفيديوهات القديمة إلى سحابتك",
    "Apps, System and Other": "التطبيقات والنظام وغيرها",
    "Only %@ free": "المتاح %@ فقط",
    "Open Offload to see what you can free up.": "افتح Offload لترى ما يمكنك تحريره.",
    "Looking for similar and blurry photos": "البحث عن الصور المتشابهة وغير الواضحة",
    "Couldn't read the original photo.": "تعذّرت قراءة الصورة الأصلية.",
    "Couldn't make a smaller copy.": "تعذّر إنشاء نسخة أصغر.",
    "The smaller copy didn't pass the check, so the original was kept.":
        "لم تجتز النسخة الأصغر الفحص، لذلك تم الاحتفاظ بالأصل.",
}


PLURALS = {
    # Counts on their own
    "%lld videos": single("%arg video", "%arg videos", CLIPS),
    "%lld days": single("%arg day", "%arg days", DAYS),
    "%lld seconds": single("%arg second", "%arg seconds", SECONDS),
    "in %lld videos": single("in %arg video", "in %arg videos", CLIPS, ar_format="في %#@n@"),
    "older than %lld days": single("older than %arg day", "older than %arg days", DAYS, ar_format="أقدم من %#@n@"),
    "free across %lld accounts": single("free across %arg account", "free across %arg accounts", ACCOUNTS,
                                        ar_format="متاحة في %#@n@"),
    "Reconnect %lld Accounts": single("Reconnect %arg Account", "Reconnect %arg Accounts", ACCOUNTS,
                                      ar_format="أعد ربط %#@n@"),
    "Review %lld Videos": single("Review %arg Video", "Review %arg Videos", CLIPS_OBJ, ar_format="مراجعة %#@n@"),
    "Delete %lld Copies": {
        "en": ("%#@n@", {"n": (1, en("Delete Copy", "Delete %arg Copies"))}),
        "ar": ("%#@n@", {"n": (1, forms("حذف النسخة", "حذف النسختين", "حذف %arg نسخ", "حذف %arg نسخة", "حذف %arg نسخة"))}),
    },
    "Moving %lld videos": single("Moving %arg video", "Moving %arg videos", CLIPS, ar_format="جارٍ نقل %#@n@"),
    "Shrinking %lld videos": single("Shrinking %arg video", "Shrinking %arg videos", CLIPS, ar_format="جارٍ تصغير %#@n@"),
    "Shrunk %lld videos": single("Shrunk %arg video", "Shrunk %arg videos", CLIPS, ar_format="تم تصغير %#@n@"),
    "%lld videos moved": single("%arg video moved", "%arg videos moved", CLIPS, ar_format="تم نقل %#@n@"),
    "%lld videos shrunk": single("%arg video shrunk", "%arg videos shrunk", CLIPS, ar_format="تم تصغير %#@n@"),
    "%lld videos uploaded": single("%arg video uploaded", "%arg videos uploaded", CLIPS, ar_format="تم رفع %#@n@"),
    "%lld videos backed up": single("%arg video backed up", "%arg videos backed up", CLIPS,
                                    ar_format="تم حفظ %#@n@ احتياطيًا"),
    "%lld videos shrunk overnight": single("%arg video shrunk overnight", "%arg videos shrunk overnight", CLIPS,
                                           ar_format="تم تصغير %#@n@ ليلًا"),
    "%lld videos waiting for Wi-Fi": single("%arg video waiting for Wi-Fi", "%arg videos waiting for Wi-Fi", CLIPS,
                                            ar_format="بانتظار Wi-Fi: ‏%#@n@"),
    "%lld videos waiting for a connection": single("%arg video waiting for a connection",
                                                   "%arg videos waiting for a connection", CLIPS,
                                                   ar_format="بانتظار الاتصال: %#@n@"),
    "%lld originals ready to delete": single("%arg original ready to delete", "%arg originals ready to delete",
                                             ORIGINALS, ar_format="جاهز للحذف: %#@n@"),
    "%lld videos will be skipped.": single("%arg video will be skipped.", "%arg videos will be skipped.", CLIPS,
                                           ar_format="سيتم تخطي %#@n@."),
    "%lld videos that haven't finished will stay as they are.": single(
        "%arg video that hasn't finished will stay as it is.",
        "%arg videos that haven't finished will stay as they are.", CLIPS,
        ar_format="ما لم يكتمل (%#@n@) سيبقى كما هو."),
    "%lld videos that haven't finished will stay on your iPhone.": single(
        "%arg video that hasn't finished will stay on your iPhone.",
        "%arg videos that haven't finished will stay on your iPhone.", CLIPS,
        ar_format="ما لم يكتمل (%#@n@) سيبقى على جهازك."),
    "%lld videos are safely in your cloud and verified, but still on this iPhone.": single(
        "%arg video is safely in your cloud and verified, but still on this iPhone.",
        "%arg videos are safely in your cloud and verified, but still on this iPhone.", CLIPS,
        ar_format="محفوظ بأمان في سحابتك وتم التحقق منه، لكنه ما زال على هذا الـ iPhone: ‏%#@n@."),
    "%lld videos were shrunk overnight. The smaller copies are in Photos; delete the originals to free the space.": single(
        "%arg video was shrunk overnight. The smaller copy is in Photos; delete the original to free the space.",
        "%arg videos were shrunk overnight. The smaller copies are in Photos; delete the originals to free the space.",
        CLIPS_OBJ,
        ar_format="تم تصغير %#@n@ ليلًا. النسخ الأصغر في الصور؛ احذف الأصليات لتحرير المساحة."),
    "Still checking %lld videos. More may appear.": single(
        "Still checking %arg video. More may appear.", "Still checking %arg videos. More may appear.", CLIPS_OBJ,
        ar_format="جارٍ فحص %#@n@. قد يظهر المزيد."),
    "Still looking through %lld videos. More results may appear.": single(
        "Still looking through %arg video. More results may appear.",
        "Still looking through %arg videos. More results may appear.", CLIPS,
        ar_format="ما زال البحث جاريًا في %#@n@. قد تظهر نتائج أخرى."),
    "%lld of these videos are in iCloud Photos, not on this iPhone. They'll be downloaded first, and shrinking them frees iCloud space rather than space here.": single(
        "%arg of these videos is in iCloud Photos, not on this iPhone. It'll be downloaded first, and shrinking it frees iCloud space rather than space here.",
        "%arg of these videos are in iCloud Photos, not on this iPhone. They'll be downloaded first, and shrinking them frees iCloud space rather than space here.",
        CLIPS,
        ar_format="من هذه الفيديوهات %#@n@ في صور iCloud وليست على هذا الـ iPhone. ستُنزّل أولًا، وتصغيرها يحرر مساحة في iCloud وليس هنا."),
    "%lld of these videos are only in iCloud Photos. They're copied to your cloud and stay in Photos and iCloud: nothing is deleted.": single(
        "%arg of these videos is only in iCloud Photos. It's copied to your cloud and stays in Photos and iCloud: nothing is deleted.",
        "%arg of these videos are only in iCloud Photos. They're copied to your cloud and stay in Photos and iCloud: nothing is deleted.",
        CLIPS,
        ar_format="من هذه الفيديوهات %#@n@ في صور iCloud فقط. ستُنسخ إلى سحابتك وتبقى في الصور وiCloud، ولن يُحذف شيء."),
    "%lld videos copied from iCloud": single("%arg video copied from iCloud", "%arg videos copied from iCloud", CLIPS,
                                             ar_format="تم نسخ %#@n@ من iCloud"),
    "%lld were only in iCloud Photos. They were copied and are still in Photos and iCloud.": single(
        "%arg was only in iCloud Photos. It was copied and is still in Photos and iCloud.",
        "%arg were only in iCloud Photos. They were copied and are still in Photos and iCloud.",
        CLIPS, ar_format="كان %#@n@ في صور iCloud فقط، فنُسخت وما زالت في الصور وiCloud."),
    "%lld couldn't be moved and are still on your iPhone.": single(
        "%arg couldn't be moved and is still on your iPhone.", "%arg couldn't be moved and are still on your iPhone.",
        CLIPS, ar_format="تعذّر نقل %#@n@، وما زالت على جهازك."),
    "%lld couldn't be shrunk and are unchanged. Try again from the Storage tab.": single(
        "%arg couldn't be shrunk and is unchanged. Try again from the Storage tab.",
        "%arg couldn't be shrunk and are unchanged. Try again from the Storage tab.", CLIPS,
        ar_format="تعذّر تصغير %#@n@ وبقيت كما هي. حاول مرة أخرى من تبويب «التخزين»."),
    "%lld skipped: already shrunk, already efficient, or they can't be shrunk yet.": single(
        "%arg skipped: already shrunk, already efficient, or it can't be shrunk yet.",
        "%arg skipped: already shrunk, already efficient, or they can't be shrunk yet.", CLIPS,
        ar_format="تم تخطي %#@n@: مصغّرة سابقًا، أو حجمها مناسب أصلًا، أو لا يمكن تصغيرها حاليًا."),
    "%lld stopped before they were shrunk. Resume from the Storage tab.": single(
        "%arg stopped before it was shrunk. Resume from the Storage tab.",
        "%arg stopped before they were shrunk. Resume from the Storage tab.", CLIPS,
        ar_format="توقف %#@n@ قبل التصغير. تابع من تبويب «التخزين»."),
    "%lld uploaded but kept on your iPhone because the cloud copy couldn't be verified.": single(
        "%arg uploaded but kept on your iPhone because the cloud copy couldn't be verified.",
        "%arg uploaded but kept on your iPhone because the cloud copy couldn't be verified.", CLIPS,
        ar_format="تم رفع %#@n@ لكنها بقيت على جهازك لأن نسخة السحابة لم يتم التحقق منها."),
    "%lld uploaded, but no smaller copy could be made, so the originals were kept on your iPhone.": single(
        "%arg uploaded, but no smaller copy could be made, so the original was kept on your iPhone.",
        "%arg uploaded, but no smaller copy could be made, so the originals were kept on your iPhone.", CLIPS,
        ar_format="تم رفع %#@n@، لكن تعذّر صنع نسخة أصغر، لذلك بقيت الأصليات على جهازك."),
    "Library is up to date. Added %lld videos.": single(
        "Library is up to date. Added %arg video.", "Library is up to date. Added %arg videos.", CLIPS_OBJ,
        ar_format="المكتبة محدّثة. تمت إضافة %#@n@."),

    # A count and other values
    "%lld videos · %@": {
        "en": ("%#@n@ · %2$@", {"n": (1, en("%arg video", "%arg videos"))}),
        "ar": ("%#@n@ · %2$@", {"n": (1, CLIPS)}),
    },
    "%lld videos (%@) are safe in your clouds. Reconnect each account to watch and restore them on this iPhone.": {
        "en": ("%#@n@ (%2$@) safe in your clouds. Reconnect each account to watch and restore them on this iPhone.",
               {"n": (1, en("%arg video is", "%arg videos are"))}),
        "ar": ("في سحاباتك %#@n@ (%2$@) محفوظة بأمان. أعد ربط كل حساب لمشاهدتها واسترجاعها على هذا الـ iPhone.",
               {"n": (1, CLIPS)}),
    },
    "%lld videos have a shrunk copy in Photos. Delete the originals to free %@.": {
        "en": ("%#@n@ a shrunk copy in Photos. Delete %#@originals@ to free %2$@.",
               {"n": (1, en("%arg video has", "%arg videos have")),
                "originals": (1, en("the original", "the originals"))}),
        "ar": ("لديك %#@n@ في الصور. احذف الأصليات لتحرير %2$@", {"n": (1, WITH_SHRUNK_COPY)}),
    },
    "%lld videos have shrunk copies in Photos. Delete the originals and %lld extra copies to free %@.": {
        "en": ("%#@n@ shrunk copies in Photos. Delete %#@originals@ and %#@extras@ to free %3$@.",
               {"n": (1, en("%arg video has", "%arg videos have")),
                "originals": (1, en("the original", "the originals")),
                "extras": (2, en("%arg extra copy", "%arg extra copies"))}),
        "ar": ("لديك %#@n@ في الصور. احذف الأصليات و%#@extras@ لتحرير %3$@",
               {"n": (1, WITH_SHRUNK_COPY),
                "extras": (2, forms("نسخة إضافية واحدة", "نسختين إضافيتين", "%arg نسخ إضافية",
                                    "%arg نسخة إضافية", "%arg نسخة إضافية"))}),
    },
    "%lld videos weren't shrunk (%@), so their originals are unchanged.": {
        "en": ("%#@n@ shrunk (%2$@), so %#@originals@ unchanged.",
               {"n": (1, en("%arg video wasn't", "%arg videos weren't")),
                "originals": (1, en("its original is", "their originals are"))}),
        "ar": ("لم يتم تصغير %#@n@ (%2$@)، لذلك بقيت الأصليات كما هي.", {"n": (1, CLIPS)}),
    },
    "%lld videos match now, saving about %@.": {
        "en": ("%#@n@ now, saving about %2$@.", {"n": (1, en("%arg video matches", "%arg videos match"))}),
        "ar": ("يطابق الآن %#@n@، بتوفير حوالي %2$@", {"n": (1, CLIPS)}),
    },
    "Your rules match %lld videos (%@). They'll move overnight while charging, or you can move them now.": {
        "en": ("Your rules match %#@n@ (%2$@). %#@they@ overnight while charging, or you can move %#@them@ now.",
               {"n": (1, en("%arg video", "%arg videos")),
                "they": (1, en("It'll move", "They'll move")),
                "them": (1, en("it", "them"))}),
        "ar": ("قواعدك تطابق %#@n@ (%2$@). ستُنقل ليلًا أثناء الشحن، أو يمكنك نقلها الآن.", {"n": (1, CLIPS_OBJ)}),
    },
    "Backed up %lld videos (%@).": {
        "en": ("Backed up %#@n@ (%2$@).", {"n": (1, en("%arg video", "%arg videos"))}),
        "ar": ("تم حفظ %#@n@ احتياطيًا (%2$@).", {"n": (1, CLIPS)}),
    },
    "Shrunk %lld videos, %@ to free.": {
        "en": ("Shrunk %#@n@, %2$@ to free.", {"n": (1, en("%arg video", "%arg videos"))}),
        "ar": ("تم تصغير %#@n@، ويمكن تحرير %2$@", {"n": (1, CLIPS)}),
    },
    "Shrink %lld large videos, save about %@": {
        "en": ("Shrink %#@n@, save about %2$@", {"n": (1, en("%arg large video", "%arg large videos"))}),
        "ar": ("صغّر %#@n@ كبيرة ووفّر حوالي %2$@",
               {"n": (1, forms("مقطعًا واحدًا", "مقطعين", "%arg مقاطع", "%arg مقطعًا", "%arg مقطع"))}),
    },
    "Shrinking %lld videos would save about %@.": {
        "en": ("Shrinking %#@n@ would save about %2$@.", {"n": (1, en("%arg video", "%arg videos"))}),
        "ar": ("تصغير %#@n@ يوفر حوالي %2$@", {"n": (1, CLIPS)}),
    },
    "Added %lld videos. %lld accounts couldn't be read.": {
        "en": ("Added %#@n@. %#@accounts@ couldn't be read.",
               {"n": (1, en("%arg video", "%arg videos")), "accounts": (2, en("%arg account", "%arg accounts"))}),
        "ar": ("تمت إضافة %#@n@. تعذّرت قراءة %#@accounts@.", {"n": (1, CLIPS_OBJ), "accounts": (2, ACCOUNTS)}),
    },
    "Delete %lld Originals (Free %@)": {
        "en": ("Delete %#@n@ (Free %2$@)", {"n": (1, en("%arg Original", "%arg Originals"))}),
        "ar": ("حذف %#@n@ (تحرير %2$@)", {"n": (1, ORIGINALS)}),
    },
    "Delete %lld Originals + %lld Copies (Free %@)": {
        "en": ("Delete %#@n@ + %#@copies@ (Free %3$@)",
               {"n": (1, en("%arg Original", "%arg Originals")), "copies": (2, en("%arg Copy", "%arg Copies"))}),
        "ar": ("حذف %#@n@ + %#@copies@ (تحرير %3$@)", {"n": (1, ORIGINALS), "copies": (2, COPIES)}),
    },
    "Deleted %lld originals, %@. Empty Photos › Recently Deleted to free it now.": {
        "en": ("Deleted %#@n@, %2$@. Empty Photos › Recently Deleted to free it now.",
               {"n": (1, en("%arg original", "%arg originals"))}),
        "ar": ("تم حذف %#@n@، %2$@. أفرغ الصور ‹ المحذوفة مؤخرًا لتحريرها الآن.", {"n": (1, ORIGINALS)}),
    },
    "Deleted %lld originals and %lld extra copies, %@. Empty Photos › Recently Deleted to free it now.": {
        "en": ("Deleted %#@n@ and %#@extras@, %3$@. Empty Photos › Recently Deleted to free it now.",
               {"n": (1, en("%arg original", "%arg originals")),
                "extras": (2, en("%arg extra copy", "%arg extra copies"))}),
        "ar": ("تم حذف %#@n@ و%#@extras@، %3$@. أفرغ الصور ‹ المحذوفة مؤخرًا لتحريرها الآن.",
               {"n": (1, ORIGINALS),
                "extras": (2, forms("نسخة إضافية واحدة", "نسختين إضافيتين", "%arg نسخ إضافية",
                                    "%arg نسخة إضافية", "%arg نسخة إضافية"))}),
    },
    "Moved %lld originals to %@, kept smaller copies, saved %@": {
        "en": ("Moved %#@n@ to %2$@, kept smaller copies, saved %3$@", {"n": (1, en("%arg original", "%arg originals"))}),
        "ar": ("تم نقل %#@n@ إلى %2$@، وبقيت النسخ الأصغر، ووفّرت %3$@", {"n": (1, ORIGINALS)}),
    },
    "Moved %lld originals to %@, kept smaller copies": {
        "en": ("Moved %#@n@ to %2$@, kept smaller copies", {"n": (1, en("%arg original", "%arg originals"))}),
        "ar": ("تم نقل %#@n@ إلى %2$@، وبقيت النسخ الأصغر", {"n": (1, ORIGINALS)}),
    },
    "Moved %lld originals, kept smaller copies, saved %@": {
        "en": ("Moved %#@n@, kept smaller copies, saved %2$@", {"n": (1, en("%arg original", "%arg originals"))}),
        "ar": ("تم نقل %#@n@، وبقيت النسخ الأصغر، ووفّرت %2$@", {"n": (1, ORIGINALS)}),
    },
    "Moved %lld originals, kept smaller copies": {
        "en": ("Moved %#@n@, kept smaller copies", {"n": (1, en("%arg original", "%arg originals"))}),
        "ar": ("تم نقل %#@n@، وبقيت النسخ الأصغر", {"n": (1, ORIGINALS)}),
    },
    # Duplicates
    "%lld copies": single("%arg copy", "%arg copies", COPIES_NOM),
    "%lld extra copies of your videos. Delete the extras to free %@.": {
        "en": ("%#@n@ of your videos. Delete the extras to free %2$@.",
               {"n": (1, en("%arg extra copy", "%arg extra copies"))}),
        "ar": ("توجد %#@n@ من فيديوهاتك. احذفها لتحرير %2$@.", {"n": (1, EXTRA_COPIES)}),
    },
    "Delete %lld Videos": single("Delete %arg Video", "Delete %arg Videos", CLIPS_OBJ, ar_format="حذف %#@n@"),
    "Delete %lld Videos (Free %@)": {
        "en": ("Delete %#@n@ (Free %2$@)", {"n": (1, en("%arg Video", "%arg Videos"))}),
        "ar": ("حذف %#@n@ (تحرير %2$@)", {"n": (1, CLIPS_OBJ)}),
    },
    "Delete %lld videos?": {
        "en": ("Delete %#@n@?", {"n": (1, en("%arg video", "%arg videos"))}),
        "ar": ("حذف %#@n@؟", {"n": (1, CLIPS_OBJ)}),
    },
    "Deleted %lld videos, %@. Empty Photos › Recently Deleted to free it now.": {
        "en": ("Deleted %#@n@, %2$@. Empty Photos › Recently Deleted to free it now.",
               {"n": (1, en("%arg video", "%arg videos"))}),
        "ar": ("تم حذف %#@n@، %2$@. أفرغ الصور ‹ المحذوفة مؤخرًا لتحريرها الآن.", {"n": (1, CLIPS)}),
    },
    # Photos, items and files
    "%lld photos · %@": {
        "en": ("%#@n@ · %2$@", {"n": (1, en("%arg photo", "%arg photos"))}),
        "ar": ("%#@n@ · %2$@", {"n": (1, PHOTOS)}),
    },
    "%lld items · %@": {
        "en": ("%#@n@ · %2$@", {"n": (1, en("%arg item", "%arg items"))}),
        "ar": ("%#@n@ · %2$@", {"n": (1, ITEMS)}),
    },
    "%lld items": {
        "en": ("%#@n@", {"n": (1, en("%arg item", "%arg items"))}),
        "ar": ("%#@n@", {"n": (1, ITEMS)}),
    },
    "Delete %lld Files (Free %@)": {
        "en": ("Delete %#@n@ (Free %2$@)", {"n": (1, en("%arg File", "%arg Files"))}),
        "ar": ("حذف %#@n@ (تحرير %2$@)", {"n": (1, FILES)}),
    },
    "Delete %lld files for good?": {
        "en": ("Delete %#@n@ for good?", {"n": (1, en("%arg file", "%arg files"))}),
        "ar": ("حذف %#@n@ نهائيًا؟", {"n": (1, FILES)}),
    },
    "Delete %lld Files": {
        "en": ("Delete %#@n@", {"n": (1, en("%arg File", "%arg Files"))}),
        "ar": ("حذف %#@n@", {"n": (1, FILES)}),
    },
    "Deleted %lld files, %@.": {
        "en": ("Deleted %#@n@, %2$@.", {"n": (1, en("%arg file", "%arg files"))}),
        "ar": ("تم حذف %#@n@، %2$@.", {"n": (1, FILES_NOM)}),
    },
    "%lld files couldn't be deleted.": {
        "en": ("%#@n@ couldn't be deleted.", {"n": (1, en("%arg file", "%arg files"))}),
        "ar": ("تعذّر حذف %#@n@.", {"n": (1, FILES)}),
    },
    "Up %@ in the last %lld days, mostly %@.": {
        "en": ("Up %1$@ in the last %#@n@, mostly %3$@.", {"n": (2, en("%arg day", "%arg days"))}),
        "ar": ("زاد الاستخدام %1$@ خلال آخر %#@n@، ومعظمه من %3$@.", {"n": (2, DAYS)}),
    },
    "Up %@ in the last %lld days.": {
        "en": ("Up %1$@ in the last %#@n@.", {"n": (2, en("%arg day", "%arg days"))}),
        "ar": ("زاد الاستخدام %1$@ خلال آخر %#@n@.", {"n": (2, DAYS)}),
    },
    "Down %@ in the last %lld days.": {
        "en": ("Down %1$@ in the last %#@n@.", {"n": (2, en("%arg day", "%arg days"))}),
        "ar": ("انخفض الاستخدام %1$@ خلال آخر %#@n@.", {"n": (2, DAYS)}),
    },
    "You add about %@ a month. At this pace it's full in about %lld days.": {
        "en": ("You add about %1$@ a month. At this pace it's full in about %#@n@.", {"n": (2, en("%arg day", "%arg days"))}),
        "ar": ("تضيف حوالي %1$@ شهريًا. بهذا المعدل يمتلئ التخزين خلال حوالي %#@n@.", {"n": (2, DAYS)}),
    },
    "Delete %lld Items (Free %@)": {
        "en": ("Delete %#@n@ (Free %2$@)", {"n": (1, en("%arg Item", "%arg Items"))}),
        "ar": ("حذف %#@n@ (تحرير %2$@)", {"n": (1, ITEMS_OBJ)}),
    },
    "Delete %lld items?": {
        "en": ("Delete %#@n@?", {"n": (1, en("%arg item", "%arg items"))}),
        "ar": ("حذف %#@n@؟", {"n": (1, ITEMS_OBJ)}),
    },
    "Delete %lld Items": {
        "en": ("Delete %#@n@", {"n": (1, en("%arg Item", "%arg Items"))}),
        "ar": ("حذف %#@n@", {"n": (1, ITEMS_OBJ)}),
    },
    "Keep %lld Stills Only (Free %@)": {
        "en": ("Keep %#@n@ Only (Free %2$@)", {"n": (1, en("%arg Still", "%arg Stills"))}),
        "ar": ("الاحتفاظ بالصورة الثابتة فقط: %#@n@ (تحرير %2$@)", {"n": (1, PHOTOS)}),
    },
    "Shrink %lld Photos (Free About %@)": {
        "en": ("Shrink %#@n@ (Free About %2$@)", {"n": (1, en("%arg Photo", "%arg Photos"))}),
        "ar": ("تصغير %#@n@ (تحرير حوالي %2$@)", {"n": (1, PHOTOS_OBJ)}),
    },
    "Move %lld Photos (%@)": {
        "en": ("Move %#@n@ (%2$@)", {"n": (1, en("%arg Photo", "%arg Photos"))}),
        "ar": ("نقل %#@n@ (%2$@)", {"n": (1, PHOTOS_OBJ)}),
    },
    "Delete %lld Photos (Free %@)": {
        "en": ("Delete %#@n@ (Free %2$@)", {"n": (1, en("%arg Photo", "%arg Photos"))}),
        "ar": ("حذف %#@n@ (تحرير %2$@)", {"n": (1, PHOTOS_OBJ)}),
    },
    "Remove the motion from %lld Live Photos?": {
        "en": ("Remove the motion from %#@n@?", {"n": (1, en("%arg Live Photo", "%arg Live Photos"))}),
        "ar": ("إزالة الحركة من %#@n@؟", {"n": (1, LIVE_PHOTOS)}),
    },
    "Shrink %lld photos?": {
        "en": ("Shrink %#@n@?", {"n": (1, en("%arg photo", "%arg photos"))}),
        "ar": ("تصغير %#@n@؟", {"n": (1, PHOTOS_OBJ)}),
    },
    "Delete %lld photos?": {
        "en": ("Delete %#@n@?", {"n": (1, en("%arg photo", "%arg photos"))}),
        "ar": ("حذف %#@n@؟", {"n": (1, PHOTOS_OBJ)}),
    },
    "Delete %lld Photos": {
        "en": ("Delete %#@n@", {"n": (1, en("%arg Photo", "%arg Photos"))}),
        "ar": ("حذف %#@n@", {"n": (1, PHOTOS_OBJ)}),
    },
    "Deleted %lld photos, %@. Empty Photos › Recently Deleted to free it now.": {
        "en": ("Deleted %#@n@, %2$@. Empty Photos › Recently Deleted to free it now.", {"n": (1, en("%arg photo", "%arg photos"))}),
        "ar": ("تم حذف %#@n@، %2$@. أفرغ الصور ‹ المحذوفة مؤخرًا لتحريرها الآن.", {"n": (1, PHOTOS_OBJ)}),
    },
    "Replaced %lld photos, saving %@. Empty Photos › Recently Deleted to free it now.": {
        "en": ("Replaced %#@n@, saving %2$@. Empty Photos › Recently Deleted to free it now.", {"n": (1, en("%arg photo", "%arg photos"))}),
        "ar": ("تم استبدال %#@n@، بتوفير %2$@. أفرغ الصور ‹ المحذوفة مؤخرًا لتحريرها الآن.", {"n": (1, PHOTOS_OBJ)}),
    },
    "Saved %lld smaller copies. The originals are still there; delete them from the Photos screen to free %@.": {
        "en": ("Saved %#@n@. The originals are still there; delete them from the Photos screen to free %2$@.", {"n": (1, en("%arg smaller copy", "%arg smaller copies"))}),
        "ar": ("تم حفظ %#@n@ بحجم أصغر. الأصول ما زالت موجودة؛ احذفها من شاشة الصور لتحرير %2$@.", {"n": (1, COPIES)}),
    },
    "%lld photos wouldn't get much smaller and were left as they are.": {
        "en": ("Left as they are because they wouldn't get much smaller: %#@n@.", {"n": (1, en("%arg photo", "%arg photos"))}),
        "ar": ("صور تُركت كما هي لأنها لن تصغر كثيرًا: %#@n@.", {"n": (1, PHOTOS)}),
    },
    "%lld photos couldn't be done and are unchanged.": {
        "en": ("Couldn't be done and unchanged: %#@n@.", {"n": (1, en("%arg photo", "%arg photos"))}),
        "ar": ("صور تعذّرت معالجتها ولم تتغير: %#@n@.", {"n": (1, PHOTOS)}),
    },
    "Burst of %lld photos": {
        "en": ("Burst of %#@n@", {"n": (1, en("%arg photo", "%arg photos"))}),
        "ar": ("لقطات متتابعة: %#@n@", {"n": (1, PHOTOS)}),
    },
    "%lld similar photos": {
        "en": ("%#@n@", {"n": (1, en("%arg similar photo", "%arg similar photos"))}),
        "ar": ("صور متشابهة: %#@n@", {"n": (1, PHOTOS)}),
    },
    "%lld items that haven't finished will stay on your iPhone.": {
        "en": ("%#@n@ will stay on your iPhone.", {"n": (1, en("%arg item that hasn't finished", "%arg items that haven't finished"))}),
        "ar": ("ما لم يكتمل سيبقى على الـ iPhone: %#@n@.", {"n": (1, ITEMS)}),
    },
    "%lld items moved": {
        "en": ("%#@n@ moved", {"n": (1, en("%arg item", "%arg items"))}),
        "ar": ("تم نقل %#@n@", {"n": (1, ITEMS_OBJ)}),
    },
    "Moving %lld items": {
        "en": ("Moving %#@n@", {"n": (1, en("%arg item", "%arg items"))}),
        "ar": ("جارٍ نقل %#@n@", {"n": (1, ITEMS_OBJ)}),
    },
    "%lld items waiting for Wi-Fi": {
        "en": ("%#@n@ waiting for Wi-Fi", {"n": (1, en("%arg item", "%arg items"))}),
        "ar": ("بانتظار Wi-Fi: %#@n@", {"n": (1, ITEMS)}),
    },
    "%lld items waiting for a connection": {
        "en": ("%#@n@ waiting for a connection", {"n": (1, en("%arg item", "%arg items"))}),
        "ar": ("بانتظار الاتصال: %#@n@", {"n": (1, ITEMS)}),
    },
}

# iPad wording where it isn't the iPhone text with "iPad" swapped in. Keys are the English source text.
IPAD = {}
