import 'package:flutter/widgets.dart';

import 'core/model.dart';
import 'core/money.dart';
import 'sync/channel.dart' show SyncFail;

/// Тексты приложения. Каждая строка задана сразу на трёх языках, поэтому
/// забыть перевод нельзя: код не соберётся.
class S {
  const S._(this.code, this.languageName);

  static const ru = S._('ru', 'Русский');
  static const vi = S._('vi', 'Tiếng Việt');
  static const en = S._('en', 'English');
  static const all = [ru, vi, en];

  /// Английский первым: он достаётся телефону с любым другим языком.
  static const locales = [Locale('en'), Locale('ru'), Locale('vi')];

  static S of(BuildContext context) =>
      byCode(Localizations.localeOf(context).languageCode) ?? en;

  static S? byCode(Object? code) {
    for (final s in all) {
      if (s.code == code) return s;
    }
    return null;
  }

  final String code;
  final String languageName;

  String _t(String ru, String vi, String en) => switch (code) {
        'ru' => ru,
        'vi' => vi,
        _ => en,
      };

  // ---- Числа ----
  // Разряды во всех языках делит пробел: точка и запятая значат в них разное.

  /// Знак перед копейками.
  String get mark => _t(',', ',', '.');
  String minor(int v, Cur c) => formatMinor(v, c, mark: mark);
  String major(double v, Cur c) => formatMajor(v, c, mark: mark);
  String curTitle(Cur c) => switch (c) {
        Cur.rub => _t('Рубли', 'Rúp', 'Roubles'),
        Cur.usd => _t('Доллары', 'Đô la', 'Dollars'),
        Cur.vnd => _t('Донги', 'Đồng', 'Dong'),
      };

  // ---- Даты ----

  static const _monthsRu = [
    'январь', 'февраль', 'март', 'апрель', 'май', 'июнь', 'июль', //
    'август', 'сентябрь', 'октябрь', 'ноябрь', 'декабрь',
  ];
  static const _monthsOfRu = [
    'января', 'февраля', 'марта', 'апреля', 'мая', 'июня', 'июля', //
    'августа', 'сентября', 'октября', 'ноября', 'декабря',
  ];
  static const _monthsEn = [
    'January', 'February', 'March', 'April', 'May', 'June', 'July', //
    'August', 'September', 'October', 'November', 'December',
  ];

  String month(int year, int month) {
    final m = _monthsRu[month - 1];
    return _t('${m[0].toUpperCase()}${m.substring(1)} $year',
        'Tháng $month năm $year', '${_monthsEn[month - 1]} $year');
  }

  String day(DateTime day) {
    final today = dayOnly(DateTime.now());
    final diff = today.difference(dayOnly(day)).inDays;
    if (diff == 0) return _t('Сегодня', 'Hôm nay', 'Today');
    if (diff == 1) return _t('Вчера', 'Hôm qua', 'Yesterday');
    final y = day.year == today.year ? '' : ' ${day.year}';
    return _t(
        '${day.day} ${_monthsOfRu[day.month - 1]}$y',
        '${day.day} tháng ${day.month}${y.isEmpty ? '' : ' năm$y'}',
        '${day.day} ${_monthsEn[day.month - 1]}$y');
  }

  String moment(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    final hm = '${d.hour.toString().padLeft(2, '0')}:'
        '${d.minute.toString().padLeft(2, '0')}';
    return '${day(d)}, $hm';
  }

  // ---- Категории ----

  /// Встроенные категории хранятся с русским именем; пока его не изменили,
  /// каждый телефон показывает его на своём языке.
  String category(Category c) {
    if (c.name.isEmpty) {
      return _t('Без категории', 'Chưa phân loại', 'No category');
    }
    for (final d in Category.defaults) {
      if (d.id == c.id && d.name == c.name) return _builtIn(c.id) ?? c.name;
    }
    return c.name;
  }

  String? _builtIn(String id) => switch (id) {
        'c-food' => _t('Продукты', 'Thực phẩm', 'Groceries'),
        'c-cafe' => _t('Кафе', 'Ăn ngoài', 'Eating out'),
        'c-transport' => _t('Транспорт', 'Đi lại', 'Transport'),
        'c-home' => _t('Жильё', 'Nhà ở', 'Housing'),
        'c-net' => _t('Связь', 'Điện thoại', 'Phone'),
        'c-health' => _t('Здоровье', 'Sức khỏe', 'Health'),
        'c-shop' => _t('Покупки', 'Mua sắm', 'Shopping'),
        'c-fun' => _t('Отдых', 'Giải trí', 'Leisure'),
        'c-travel' => _t('Поездки', 'Du lịch', 'Travel'),
        'c-gift' => _t('Подарки', 'Quà tặng', 'Gifts'),
        'c-other' => _t('Другое', 'Khác', 'Other'),
        'i-salary' => _t('Зарплата', 'Lương', 'Salary'),
        'i-side' => _t('Подработка', 'Làm thêm', 'Side job'),
        'i-gift' => _t('Подарок', 'Được tặng', 'Gift'),
        'i-interest' => _t('Проценты', 'Tiền lãi', 'Interest'),
        'i-other' => _t('Другое', 'Khác', 'Other'),
        _ => null,
      };

  // ---- Общее ----

  String get appName => _t('Финансы', 'Tài chính', 'Finance');
  String get dayBack => _t('На день назад', 'Lùi một ngày', 'Previous day');
  String get dayForward => _t('На день вперёд', 'Tới một ngày', 'Next day');
  String get toToday =>
      _t('Вернуться к сегодня', 'Về hôm nay', 'Back to today');
  String get cancel => _t('Отмена', 'Hủy', 'Cancel');
  String get done => _t('Готово', 'Xong', 'Done');
  String get close => _t('Закрыть', 'Đóng', 'Close');
  String get delete => _t('Удалить', 'Xóa', 'Delete');
  String get save => _t('Сохранить', 'Lưu', 'Save');
  String get add => _t('Добавить', 'Thêm', 'Add');
  String get income => _t('Доход', 'Thu nhập', 'Income');
  String get expense => _t('Расход', 'Chi tiêu', 'Expense');
  String get incomes => _t('Доходы', 'Thu nhập', 'Income');
  String get expenses => _t('Расходы', 'Chi tiêu', 'Expenses');
  String get amount => _t('Сумма', 'Số tiền', 'Amount');
  String get note => _t('Заметка', 'Ghi chú', 'Note');
  String get checkAmount =>
      _t('Проверьте сумму', 'Kiểm tra lại số tiền', 'Check the amount');
  String get showIn => _t('Показывать в', 'Hiển thị bằng', 'Show in');

  // ---- Главный экран ----

  String get tabEntry => _t('Ввод', 'Nhập', 'Add');
  String get tabHistory => _t('История', 'Lịch sử', 'History');
  String get tabAnalysis => _t('Анализ', 'Phân tích', 'Analysis');
  String get tabForecast => _t('Прогноз', 'Dự báo', 'Forecast');
  String get saveFailed => _t('Не удалось сохранить данные на телефон',
      'Không lưu được dữ liệu vào điện thoại', "Couldn't save data to the phone");
  String get saveFailedHint => _t(
      'Проверьте свободное место и не закрывайте приложение',
      'Kiểm tra dung lượng trống và đừng đóng ứng dụng',
      "Check the free space and don't close the app");
  String get synced => _t('Синхронизировано', 'Đã đồng bộ', 'Synced');
  String get otherOffline => _t('Второй телефон не в сети',
      'Điện thoại kia không trực tuyến', 'The other phone is offline');
  String damaged(String path) => _t(
      'Файл данных повреждён: $path\n\n'
          'Приложение ничего не изменило в этом файле.',
      'Tệp dữ liệu bị hỏng: $path\n\n'
          'Ứng dụng không thay đổi gì trong tệp này.',
      'The data file is damaged: $path\n\n'
          "The app hasn't changed anything in this file.");

  // ---- Ввод ----

  String get undo => _t('Отменить', 'Hoàn tác', 'Undo');
  String get erase => _t('Стереть', 'Xóa số', 'Erase');
  String get amountFirst => _t('Сначала наберите сумму',
      'Hãy nhập số tiền trước', 'Enter the amount first');
  String get amountThenCategory => _t('Сумма, затем категория',
      'Số tiền, rồi chọn danh mục', 'Amount, then category');

  // ---- История ----

  String get historyEmpty => _t(
      'Здесь появятся траты и доходы.\n'
          'Наберите сумму на вкладке «$tabEntry» и нажмите категорию.',
      'Các khoản thu chi sẽ hiện ở đây.\n'
          'Nhập số tiền ở thẻ “$tabEntry” rồi chọn danh mục.',
      'Your expenses and income will appear here.\n'
          'Enter an amount on the “$tabEntry” tab and tap a category.');
  String spent(String sum) => _t('траты $sum', 'đã chi $sum', 'spent $sum');

  // ---- Анализ ----

  String get prevMonth =>
      _t('Предыдущий месяц', 'Tháng trước', 'Previous month');
  String get nextMonth => _t('Следующий месяц', 'Tháng sau', 'Next month');
  String get overspent =>
      _t('Потрачено сверх дохода', 'Chi vượt thu nhập', 'Spent above income');
  String get left => _t('Осталось', 'Còn lại', 'Left');
  String get shareOfIncome =>
      _t('Доля от дохода', 'Tỷ lệ so với thu nhập', 'Share of income');
  String get noIncome => _t('В этом месяце доходов нет',
      'Tháng này chưa có thu nhập', 'No income this month');
  String get noExpenses => _t('В этом месяце расходов нет',
      'Tháng này chưa có chi tiêu', 'No expenses this month');

  // ---- Прогноз ----

  String get atCurrent => _t('При текущих тратах и доходах',
      'Với mức thu chi hiện tại', 'At your current income and expenses');
  String get forecastEmpty => _t(
      'Запишите первые траты и доходы — здесь появится средний месяц.',
      'Hãy ghi các khoản thu chi đầu tiên, mức trung bình tháng sẽ hiện ở đây.',
      'Add your first expenses and income to see an average month here.');
  String get incomePerMonth =>
      _t('Доход в месяц', 'Thu nhập mỗi tháng', 'Income per month');
  String get expensePerMonth =>
      _t('Расход в месяц', 'Chi tiêu mỗi tháng', 'Expenses per month');
  String _days(int n) => _t('$n дн.', '$n ngày', n == 1 ? '1 day' : '$n days');
  String rough(int days) => _t(
      'Записи всего за ${_days(days)}, оценка грубая: разовые траты учтены '
          'один раз, повторяющиеся — на весь месяц.',
      'Mới có dữ liệu ${_days(days)} nên chỉ là ước tính: khoản chi một lần '
          'được tính một lần, khoản lặp lại được tính cho cả tháng.',
      'Only ${_days(days)} of records, so this is a rough estimate: one-off '
          'expenses count once, repeated ones are spread over the month.');
  String average(int days) => _t(
      'В среднем за последние ${_days(days)}',
      'Trung bình trong ${_days(days)} gần đây',
      'Average over the last ${_days(days)}');
  String get ifOtherIncome => _t('Если доход будет другим',
      'Nếu thu nhập thay đổi', 'If your income were different');
  String averageHint(String sum) =>
      _t('средний $sum', 'trung bình $sum', 'average $sum');
  String get enterIncome => _t(
      'Введите доход. Если расход не указан, возьму ваш средний.',
      'Hãy nhập thu nhập. Nếu bỏ trống chi tiêu, mức trung bình của bạn '
          'sẽ được dùng.',
      'Enter an income. If expenses are empty, your average is used.');
  String get shortPerMonth =>
      _t('Не хватает в месяц', 'Thiếu mỗi tháng', 'Short per month');
  String get savePerMonth => _t(
      'Откладывать в месяц', 'Để dành mỗi tháng', 'Can save per month');
  String get in3Months => _t('За 3 месяца', 'Sau 3 tháng', 'In 3 months');
  String get in6Months => _t('За полгода', 'Sau 6 tháng', 'In 6 months');
  String get inYear => _t('За год', 'Sau 1 năm', 'In a year');

  // ---- Настройки ----

  String get settings => _t('Настройки', 'Cài đặt', 'Settings');
  String get mainCur =>
      _t('Основная валюта', 'Tiền tệ chính', 'Main currency');
  String get mainCurHint => _t(
      'С неё начинаются ввод и все итоги. Записи остаются в своей валюте.',
      'Dùng khi nhập và cho mọi số tổng. Các khoản đã ghi giữ nguyên tiền tệ.',
      'Used for new entries and all totals. Records keep their own currency.');
  String get language => _t('Язык', 'Ngôn ngữ', 'Language');
  String get asOnPhone =>
      _t('Как в телефоне', 'Theo điện thoại', 'Same as phone');
  String get phones => _t('Телефоны', 'Điện thoại', 'Phones');
  String get phone => _t('Телефон', 'Điện thoại', 'Phone');
  String get thisPhone => _t(
      'Этот телефон. Имя видно у общих записей',
      'Điện thoại này. Tên hiện ở các giao dịch chung',
      'This phone. The name is shown on shared records');
  String get phoneName => _t('Имя телефона', 'Tên điện thoại', 'Phone name');
  String lastSync(String when) =>
      _t('Обмен: $when', 'Đồng bộ: $when', 'Synced: $when');
  String get showQr => _t('Показать QR', 'Hiện mã QR', 'Show QR');
  String get scan => _t('Сканировать', 'Quét mã', 'Scan');
  String get syncing => _t('Синхронизация…', 'Đang đồng bộ…', 'Syncing…');
  String get syncNow =>
      _t('Синхронизировать сейчас', 'Đồng bộ ngay', 'Sync now');
  String get unlink => _t('Отвязать', 'Hủy liên kết', 'Unlink');
  String get unlinkTitle => _t('Отвязать этот телефон?',
      'Hủy liên kết điện thoại này?', 'Unlink this phone?');
  String get unlinkText => _t(
      'Обмен со всеми связанными телефонами прекратится. Записи останутся '
          'на каждом. Чтобы связать снова, понадобится новый QR.',
      'Việc đồng bộ với mọi điện thoại đã liên kết sẽ dừng lại. Dữ liệu vẫn '
          'còn trên từng máy. Muốn liên kết lại, bạn cần mã QR mới.',
      'Syncing with all linked phones will stop. The records stay on each '
          "phone. You'll need a new QR code to link again.");
  String get linkHint => _t(
      'На одном телефоне покажите QR, на другом отсканируйте. Оба должны '
          'быть в одной Wi-Fi сети. Дальше обмен идёт сам, когда приложение '
          'открыто на обоих.',
      'Hiện mã QR trên một điện thoại và quét bằng điện thoại kia. Cả hai '
          'phải dùng chung mạng Wi-Fi. Sau đó dữ liệu tự đồng bộ khi ứng dụng '
          'đang mở trên cả hai máy.',
      'Show the QR code on one phone and scan it with the other. Both must be '
          'on the same Wi-Fi network. After that they sync on their own while '
          'the app is open on both.');
  String get connecting => _t('Подключаюсь…', 'Đang kết nối…', 'Connecting…');
  String get linked => _t('Готово: данные общие',
      'Xong: dữ liệu đã dùng chung', 'Done: your data is now shared');
  String get noAnswer => _t(
      'Второй телефон не отвечает. Проверьте, что оба в одной Wi-Fi сети '
          'и QR открыт на экране',
      'Điện thoại kia không trả lời. Hãy kiểm tra cả hai dùng chung mạng '
          'Wi-Fi và mã QR đang mở trên màn hình',
      "The other phone isn't responding. Check that both are on the same "
          'Wi-Fi network and the QR code is open');

  String get rates => _t('Курсы', 'Tỷ giá', 'Exchange rates');
  String get rateManual =>
      _t('Задан вручную', 'Nhập thủ công', 'Set manually');
  String get rateBuiltIn => _t(
      'Встроенный курс на 30.12.2026, свежий ещё не загружен',
      'Tỷ giá có sẵn ngày 30/12/2026, chưa tải tỷ giá mới',
      'Built-in rate from 30 December 2026, no fresh one loaded yet');
  String rateUpdated(String when) =>
      _t('Обновлён: $when', 'Cập nhật: $when', 'Updated: $when');
  String get rateLoad =>
      _t('Обновить из интернета', 'Cập nhật từ internet', 'Update online');
  String get rateLoaded =>
      _t('Курс обновлён', 'Đã cập nhật tỷ giá', 'Rates updated');
  String get rateFailed => _t('Не удалось загрузить курс',
      'Không tải được tỷ giá', "Couldn't load the rates");
  String get rateSet => _t('Задать вручную', 'Nhập thủ công', 'Set manually');
  String get rubPerUsd =>
      _t('Рублей за 1 доллар', 'Số rúp cho 1 đô la', 'Roubles per dollar');
  String get vndPerUsd =>
      _t('Донгов за 1 доллар', 'Số đồng cho 1 đô la', 'Dong per dollar');
  String get ratePositive => _t('Курс должен быть больше нуля',
      'Tỷ giá phải lớn hơn 0', 'The rate must be above zero');

  String get incomeCategories =>
      _t('Категории доходов', 'Danh mục thu nhập', 'Income categories');
  String get expenseCategories =>
      _t('Категории расходов', 'Danh mục chi tiêu', 'Expense categories');
  String get newCategory => _t('Новая категория, можно с эмодзи',
      'Danh mục mới, có thể thêm emoji', 'New category, emoji optional');
  String get categoryTitle => _t('Категория', 'Danh mục', 'Category');

  String get dataFile => _t('Файл с данными', 'Tệp dữ liệu', 'Data file');
  String get exportFile => _t('Сохранить или отправить файл',
      'Lưu hoặc gửi tệp', 'Save or send a file');
  String get exportHint => _t(
      'Копия или обмен, когда телефоны далеко. Файл не зашифрован',
      'Để sao lưu hoặc chuyển dữ liệu khi hai máy ở xa. Tệp không được mã hóa',
      "A backup, or a way to sync when the phones are apart. The file isn't "
          'encrypted');
  String get importFile => _t('Загрузить файл', 'Mở tệp', 'Load a file');
  String get importHint => _t('Записи добавятся к имеющимся без повторов',
      'Giao dịch được thêm vào, không bị trùng', 'Adds records without duplicates');
  String get importNothing => _t('Нового в файле нет',
      'Tệp không có gì mới', 'Nothing new in the file');
  String imported(int n) => _t(
      'Обновлено записей: $n', 'Số mục đã cập nhật: $n', 'Records updated: $n');
  String get notOurFile => _t(
      'Это не файл приложения «$appName»',
      'Đây không phải tệp của ứng dụng “$appName”',
      "This isn't a file from the “$appName” app");

  // ---- Уведомления банков ----

  String get bankTitle => _t('Траты из уведомлений банка',
      'Chi tiêu từ thông báo ngân hàng', 'Expenses from bank notifications');
  String get bankHint => _t(
      'Сумма записывается сама, останется выбрать категорию',
      'Số tiền được ghi tự động, bạn chỉ cần chọn danh mục',
      'Amounts are added automatically, you only pick a category');
  String pending(int n) => _t('Ждут категории: $n',
      'Chờ chọn danh mục: $n', 'Waiting for a category: $n');
  String get pendingTitle =>
      _t('Выберите категории', 'Chọn danh mục', 'Pick categories');
  String get pendingEmpty => _t('Всё разобрано', 'Đã xong hết', 'All done');
  String get notExpense =>
      _t('Не записывать', 'Không ghi', "Don't record");
  String get bankAccess => _t('Доступ к уведомлениям',
      'Quyền đọc thông báo', 'Notification access');
  String get bankAccessOn => _t('Включён', 'Đã bật', 'On');
  String get bankAccessOff => _t(
      'Выключен. Нажмите и включите «$appName»',
      'Đang tắt. Nhấn để bật cho “$appName”',
      'Off. Tap to turn it on for “$appName”');
  String get bankRestricted => _t(
      'Переключатель не нажимается? Откройте сведения о приложении, '
          'в меню ⋮ выберите «Разрешить ограниченные настройки» и вернитесь.',
      'Không bật được? Mở thông tin ứng dụng, trong menu ⋮ chọn '
          '“Cho phép chế độ cài đặt bị hạn chế” rồi quay lại.',
      "Can't turn it on? Open the app info, choose “Allow restricted "
          'settings” in the ⋮ menu, then come back.');
  String get appInfo => _t('Сведения о приложении', 'Thông tin ứng dụng', 'App info');
  String get bankApps => _t('Какие приложения читать',
      'Đọc thông báo từ ứng dụng nào', 'Apps to read');
  String get bankAppsHint => _t(
      'Уведомления остальных приложений не читаются. Отметьте и кошелёк, '
          'и банк: если об одной оплате сразу сообщат оба, запишется одна трата.',
      'Thông báo của các ứng dụng khác không được đọc. Hãy chọn cả ví lẫn '
          'ngân hàng: nếu cả hai cùng báo một giao dịch, chỉ ghi một lần.',
      'Notifications from other apps are never read. Tick both your wallet and '
          'your bank: if both report the same payment at once, it is added once.');
  String get search => _t('Поиск', 'Tìm kiếm', 'Search');
  String get bankLog => _t('Последние уведомления',
      'Thông báo gần đây', 'Recent notifications');
  String get bankLogEmpty => _t(
      'Пока ничего не приходило', 'Chưa có thông báo nào', 'Nothing yet');
  String get bankLogHint => _t(
      'Хранятся только на этом телефоне. Нажмите, чтобы скопировать текст.',
      'Chỉ lưu trên điện thoại này. Nhấn để sao chép nội dung.',
      'Kept on this phone only. Tap to copy the text.');
  String get recognized => _t('Записано', 'Đã ghi', 'Added');
  String get notRecognized =>
      _t('Операция не найдена', 'Không thấy giao dịch', 'No transaction found');
  String get copied => _t('Скопировано', 'Đã sao chép', 'Copied');
  String get hiddenTitle => _t('Текст уведомления скрыт',
      'Nội dung thông báo bị ẩn', 'Notification text hidden');
  String get hiddenHint => _t(
      'Телефон принял сумму за секретный код. Нажмите и выключите внизу '
          'списка «Улучшенные уведомления».',
      'Điện thoại nhầm số tiền với mã bí mật. Nhấn rồi tắt “Thông báo nâng '
          'cao” ở cuối danh sách.',
      'The phone mistook the amount for a secret code. Tap, then turn off '
          '“Enhanced notifications” at the bottom of the list.');
  String get iosSteps => _t(
      'iPhone не даёт приложениям читать чужие уведомления, но это умеют '
          '«Команды». Настройте один раз (нужна iOS 27):\n\n'
          '1. Откройте «Команды» → «Автоматизация» → «+».\n'
          '2. Выберите «Уведомление» и укажите приложение банка.\n'
          '3. Добавьте действие «Добавить сообщение банка».\n'
          '4. В «Заголовок» подставьте Title уведомления, в «Текст» — Body.\n'
          '5. Оставьте немедленный запуск без вопросов.\n\n'
          'На iOS 17–26 вместо уведомления выберите «Сообщение» (SMS банка) '
          'или «Транзакция» (оплата через Apple Pay) и передайте в «Текст» '
          'сообщение либо сумму и магазин.',
      'iPhone không cho ứng dụng đọc thông báo của ứng dụng khác, nhưng Phím '
          'tắt làm được. Cài một lần (cần iOS 27):\n\n'
          '1. Mở Phím tắt → Tự động hóa → “+”.\n'
          '2. Chọn Thông báo và chọn ứng dụng ngân hàng.\n'
          '3. Thêm tác vụ “Thêm tin nhắn ngân hàng”.\n'
          '4. Ở “Tiêu đề” chọn Title của thông báo, ở “Nội dung” chọn Body.\n'
          '5. Để chạy ngay, không cần hỏi.\n\n'
          'Với iOS 17–26, thay thông báo bằng Tin nhắn (SMS ngân hàng) hoặc '
          'Giao dịch (Apple Pay) và đưa tin nhắn, hoặc số tiền và cửa hàng, '
          'vào “Nội dung”.',
      "iPhone doesn't let apps read other apps' notifications, but Shortcuts "
          'can. Set it up once (iOS 27 required):\n\n'
          '1. Open Shortcuts → Automation → “+”.\n'
          "2. Choose Notification and pick your bank's app.\n"
          '3. Add the “Add bank message” action.\n'
          "4. Set “Title” to the notification's Title and “Message” to Body.\n"
          '5. Keep it running immediately, without asking.\n\n'
          'On iOS 17–26 use Message (bank SMS) or Transaction (Apple Pay) '
          'instead, and pass the message, or the amount and merchant, '
          'to “Message”.');

  // ---- QR ----

  String get linkPhones =>
      _t('Связать телефоны', 'Liên kết điện thoại', 'Link phones');
  String linkedWith(String name) => _t('Готово: данные общие с «$name».',
      'Xong: đã dùng chung dữ liệu với “$name”.',
      'Done: your data is shared with “$name”.');
  String get noWifi => _t(
      'Телефон не подключён к Wi-Fi.\n'
          'Подключите оба к одной сети или раздайте её с одного из них.',
      'Điện thoại chưa kết nối Wi-Fi.\n'
          'Hãy cho cả hai vào cùng một mạng hoặc phát Wi-Fi từ một máy.',
      "The phone isn't connected to Wi-Fi.\n"
          'Join both to one network or share a hotspot from one of them.');
  String get qrHint => _t(
      'На втором телефоне: $settings → $scan.\n\n'
          'Не закрывайте этот экран, пока не появится «$done». '
          'Код открывает доступ к вашим данным: не публикуйте его.',
      'Trên điện thoại kia: $settings → $scan.\n\n'
          'Đừng đóng màn hình này cho đến khi hiện “$done”. '
          'Mã này mở quyền truy cập dữ liệu của bạn: đừng chia sẻ công khai.',
      'On the other phone: $settings → $scan.\n\n'
          'Keep this screen open until you see “$done”. '
          "The code gives access to your data: don't share it publicly.");
  String get pointAtQr =>
      _t('Наведите на QR-код', 'Hướng máy vào mã QR', 'Point at the QR code');
  String get noCamera => _t(
      'Нет доступа к камере.\nРазрешите его в настройках телефона.',
      'Không có quyền dùng camera.\nHãy cho phép trong cài đặt điện thoại.',
      'No access to the camera.\nAllow it in the phone settings.');
  String get cameraFailed => _t(
      'Камера не запустилась. Закройте экран и попробуйте снова.',
      'Camera không khởi động được. Hãy đóng màn hình và thử lại.',
      "The camera didn't start. Close this screen and try again.");

  // ---- Ошибки обмена ----

  String syncFail(SyncFail f) => switch (f) {
        SyncFail.offline => _t('Не в сети', 'Không trực tuyến', 'Offline'),
        SyncFail.broken => _t('Обмен прервался, повторю сам',
            'Đồng bộ bị ngắt, sẽ tự thử lại', 'Sync was interrupted, will retry'),
        SyncFail.notLinked => _t(
            'Телефоны не связаны: отсканируйте QR-код ещё раз',
            'Hai máy chưa liên kết: hãy quét lại mã QR',
            "The phones aren't linked: scan the QR code again"),
        SyncFail.notOurApp => _t(
            'Отвечает не приложение «$appName»',
            'Thiết bị trả lời không phải ứng dụng “$appName”',
            "The device that answered isn't running “$appName”"),
        SyncFail.badData => _t('Получены неверные данные',
            'Dữ liệu nhận được không hợp lệ', 'Received invalid data'),
        SyncFail.tooMuch =>
          _t('Слишком много данных', 'Quá nhiều dữ liệu', 'Too much data'),
      };
}
