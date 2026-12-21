/// One text in the languages that are not written at the `tr(_:_:)` call site.
struct Translation: Sendable {
    let es: String
    let de: String
    let fr: String
    let ja: String
}

/// Translations looked up by `tr(_:_:)`, keyed by the English text. `{1}`, `{2}`, … stand for
/// the values inserted at the call site and may appear in another order.
///
/// `LocalizationTests` checks that every text in the code has a row here and that no row is
/// left over, so changing an English text means changing its key as well.
///
/// `\u{A0}` is the no-break space French puts before a colon and inside quotation marks.
enum Translations {
    static let table: [String: Translation] = [

        // MARK: Exported files

        "Source": .init(es: "Origen", de: "Quelle", fr: "Source", ja: "ソース"),
        "Conversation ID": .init(es: "ID de la conversación", de: "Unterhaltungs-ID", fr: "ID de la conversation", ja: "会話ID"),
        "Working directory": .init(es: "Directorio de trabajo", de: "Arbeitsverzeichnis", fr: "Répertoire de travail", ja: "作業ディレクトリ"),
        "Created": .init(es: "Fecha de creación", de: "Erstellt am", fr: "Date de création", ja: "作成日時"),
        "Last activity": .init(es: "Última actividad", de: "Letzte Aktivität", fr: "Dernière activité", ja: "最終アクティビティ"),
        "Exported": .init(es: "Fecha de exportación", de: "Exportiert am", fr: "Date d’exportation", ja: "書き出し日時"),
        "Range": .init(es: "Selección", de: "Auswahl", fr: "Sélection", ja: "書き出し範囲"),
        "{1} of {2} selected": .init(es: "{1} de {2} seleccionados", de: "{1} von {2} ausgewählt", fr: "{1} sur {2} sélectionnés", ja: "{2}件中{1}件を選択"),
        "Included content": .init(es: "Contenido incluido", de: "Enthaltene Inhalte", fr: "Contenu inclus", ja: "含まれる内容"),
        ", ": .init(es: ", ", de: ", ", fr: ", ", ja: "、"),
        "; ": .init(es: "; ", de: "; ", fr: "\u{A0}; ", ja: "；"),
        "{1}: {2}": .init(es: "{1}: {2}", de: "{1}: {2}", fr: "{1}\u{A0}: {2}", ja: "{1}：{2}"),
        "{1}: {2}\n": .init(es: "{1}: {2}\n", de: "{1}: {2}\n", fr: "{1}\u{A0}: {2}\n", ja: "{1}：{2}\n"),
        "{1}: `{2}`": .init(es: "{1}: `{2}`", de: "{1}: `{2}`", fr: "{1}\u{A0}: `{2}`", ja: "{1}：`{2}`"),
        "**{1}:**\n\n": .init(es: "**{1}:**\n\n", de: "**{1}:**\n\n", fr: "**{1}\u{A0}:**\n\n", ja: "**{1}：**\n\n"),
        "[{1}]": .init(es: "[{1}]", de: "[{1}]", fr: "[{1}]", ja: "【{1}】"),
        "| Field | Value |\n|---|---|\n": .init(
            es: "| Campo | Valor |\n|---|---|\n",
            de: "| Feld | Wert |\n|---|---|\n",
            fr: "| Champ | Valeur |\n|---|---|\n",
            ja: "| 項目 | 内容 |\n|---|---|\n"),
        "<details>\n<summary>Output</summary>\n\n": .init(
            es: "<details>\n<summary>Salida</summary>\n\n",
            de: "<details>\n<summary>Ausgabe</summary>\n\n",
            fr: "<details>\n<summary>Sortie</summary>\n\n",
            ja: "<details>\n<summary>出力</summary>\n\n"),
        "*(End of sub-agent: {1})*\n\n": .init(
            es: "*(Fin del subagente: {1})*\n\n",
            de: "*(Ende des Subagenten: {1})*\n\n",
            fr: "*(Fin du sous-agent\u{A0}: {1})*\n\n",
            ja: "*（サブエージェント終了：{1}）*\n\n"),
        "[End of sub-agent: {1}]": .init(
            es: "[Fin del subagente: {1}]",
            de: "[Ende des Subagenten: {1}]",
            fr: "[Fin du sous-agent\u{A0}: {1}]",
            ja: "【サブエージェント終了：{1}】"),
        "Conversation: {1}\n": .init(es: "Conversación: {1}\n", de: "Unterhaltung: {1}\n", fr: "Conversation\u{A0}: {1}\n", ja: "会話：{1}\n"),
        "(Output)": .init(es: "(Salida)", de: "(Ausgabe)", fr: "(Sortie)", ja: "（出力）"),
        "{1}\n… (truncated, originally {2} characters)": .init(
            es: "{1}\n… (recortado, originalmente {2} caracteres)",
            de: "{1}\n… (gekürzt, ursprünglich {2} Zeichen)",
            fr: "{1}\n… (tronqué, {2} caractères à l’origine)",
            ja: "{1}\n…（省略、元の長さは{2}文字）"),

        // MARK: Sources, roles and content types

        "ChatGPT (Codex)": .init(es: "ChatGPT (Codex)", de: "ChatGPT (Codex)", fr: "ChatGPT (Codex)", ja: "ChatGPT（Codex）"),
        "Claude (Claude Code)": .init(es: "Claude (Claude Code)", de: "Claude (Claude Code)", fr: "Claude (Claude Code)", ja: "Claude（Claude Code）"),
        "Claude desktop app": .init(es: "App de escritorio de Claude", de: "Claude-Desktop-App", fr: "App de bureau Claude", ja: "Claudeデスクトップアプリ"),
        "Question": .init(es: "Pregunta", de: "Frage", fr: "Question", ja: "質問"),
        "Answer": .init(es: "Respuesta", de: "Antwort", fr: "Réponse", ja: "回答"),
        "User": .init(es: "Usuario", de: "Benutzer", fr: "Utilisateur", ja: "ユーザー"),
        "Assistant": .init(es: "Asistente", de: "Assistent", fr: "Assistant", ja: "アシスタント"),
        "Tool": .init(es: "Herramienta", de: "Tool", fr: "Outil", ja: "ツール"),
        "Tools": .init(es: "Herramientas", de: "Tools", fr: "Outils", ja: "ツール"),
        "System": .init(es: "Sistema", de: "System", fr: "Système", ja: "システム"),
        "Messages": .init(es: "Mensajes", de: "Nachrichten", fr: "Messages", ja: "メッセージ"),
        "Reasoning": .init(es: "Razonamiento", de: "Denkprozess", fr: "Raisonnement", ja: "推論"),
        "Reasoning summary": .init(es: "Resumen del razonamiento", de: "Zusammenfassung des Denkprozesses", fr: "Résumé du raisonnement", ja: "推論の要約"),
        "Tool call": .init(es: "Llamada a herramienta", de: "Tool-Aufruf", fr: "Appel d’outil", ja: "ツール呼び出し"),
        "Tool calls and command output": .init(
            es: "Llamadas a herramientas y salida de comandos",
            de: "Tool-Aufrufe und Befehlsausgaben",
            fr: "Appels d’outils et sorties de commandes",
            ja: "ツール呼び出しとコマンド出力"),
        "File change": .init(es: "Cambio en archivo", de: "Dateiänderung", fr: "Modification de fichier", ja: "ファイルの変更"),
        "File changes": .init(es: "Cambios en archivos", de: "Dateiänderungen", fr: "Modifications de fichiers", ja: "ファイルの変更内容"),
        "Files": .init(es: "Archivos", de: "Dateien", fr: "Fichiers", ja: "ファイル"),
        "Sub-agent": .init(es: "Subagente", de: "Subagent", fr: "Sous-agent", ja: "サブエージェント"),
        "Sub-agent ({1})": .init(es: "Subagente ({1})", de: "Subagent ({1})", fr: "Sous-agent ({1})", ja: "サブエージェント（{1}）"),
        "Sub-agents": .init(es: "Subagentes", de: "Subagenten", fr: "Sous-agents", ja: "サブエージェント"),
        "Sub-agents: {1}": .init(es: "Subagentes: {1}", de: "Subagenten: {1}", fr: "Sous-agents\u{A0}: {1}", ja: "サブエージェント：{1}"),
        "Sub-agent conversations": .init(es: "Conversaciones de subagentes", de: "Subagenten-Unterhaltungen", fr: "Conversations des sous-agents", ja: "サブエージェントの会話"),
        "System message": .init(es: "Mensaje del sistema", de: "Systemmeldung", fr: "Message système", ja: "システムメッセージ"),
        "System messages and errors": .init(es: "Mensajes del sistema y errores", de: "Systemmeldungen und Fehler", fr: "Messages système et erreurs", ja: "システムメッセージとエラー"),

        // MARK: Details of transcript entries

        "Type": .init(es: "Tipo", de: "Typ", fr: "Type", ja: "種類"),
        "Status": .init(es: "Estado", de: "Status", fr: "État", ja: "状態"),
        "Error": .init(es: "Error", de: "Fehler", fr: "Erreur", ja: "エラー"),
        "Error: ": .init(es: "Error: ", de: "Fehler: ", fr: "Erreur\u{A0}: ", ja: "エラー："),
        "API error": .init(es: "Error de la API", de: "API-Fehler", fr: "Erreur d’API", ja: "APIエラー"),
        "Canceled": .init(es: "Cancelado", de: "Abgebrochen", fr: "Annulé", ja: "キャンセル済み"),
        "Yes": .init(es: "Sí", de: "Ja", fr: "Oui", ja: "はい"),
        "No": .init(es: "No", de: "Nein", fr: "Non", ja: "いいえ"),
        "Unknown": .init(es: "Desconocido", de: "Unbekannt", fr: "Inconnu", ja: "不明"),
        "Description": .init(es: "Descripción", de: "Beschreibung", fr: "Description", ja: "説明"),
        "Change description": .init(es: "Descripción del cambio", de: "Beschreibung der Änderung", fr: "Description de la modification", ja: "変更の説明"),
        "Add": .init(es: "Añadir", de: "Hinzufügen", fr: "Ajout", ja: "追加"),
        "Update": .init(es: "Modificar", de: "Ändern", fr: "Modification", ja: "変更"),
        "Delete": .init(es: "Eliminar", de: "Löschen", fr: "Suppression", ja: "削除"),
        "Write": .init(es: "Escribir", de: "Schreiben", fr: "Écriture", ja: "書き込み"),
        "Overwrite": .init(es: "Sobrescribir", de: "Überschreiben", fr: "Remplacement", ja: "上書き"),
        "Moved to": .init(es: "Movido a", de: "Verschoben nach", fr: "Déplacé vers", ja: "移動先"),
        "Path": .init(es: "Ruta", de: "Pfad", fr: "Chemin", ja: "パス"),
        "Role": .init(es: "Función", de: "Rolle", fr: "Rôle", ja: "役割"),
        "Model": .init(es: "Modelo", de: "Modell", fr: "Modèle", ja: "モデル"),
        "Phase": .init(es: "Fase", de: "Phase", fr: "Phase", ja: "段階"),
        "Commentary": .init(es: "Comentario", de: "Kommentar", fr: "Commentaire", ja: "途中経過"),
        "Final answer": .init(es: "Respuesta final", de: "Endgültige Antwort", fr: "Réponse finale", ja: "最終回答"),
        "**Plan**\n\n": .init(es: "**Plan**\n\n", de: "**Plan**\n\n", fr: "**Plan**\n\n", ja: "**計画**\n\n"),
        "Run command": .init(es: "Ejecutar comando", de: "Befehl ausführen", fr: "Exécuter une commande", ja: "コマンドの実行"),
        "Runs in background": .init(es: "En segundo plano", de: "Im Hintergrund", fr: "En arrière-plan", ja: "バックグラウンド実行"),
        "Exit code": .init(es: "Código de salida", de: "Exit-Code", fr: "Code de sortie", ja: "終了コード"),
        "Duration": .init(es: "Duración", de: "Dauer", fr: "Durée", ja: "所要時間"),
        "{1} ms": .init(es: "{1} ms", de: "{1} ms", fr: "{1} ms", ja: "{1}ミリ秒"),
        "%.1f s": .init(es: "%.1f s", de: "%.1f s", fr: "%.1f s", ja: "%.1f秒"),
        "Succeeded": .init(es: "Correcto", de: "Erfolgreich", fr: "Réussi", ja: "成功"),
        "Function output": .init(es: "Salida de la función", de: "Funktionsausgabe", fr: "Sortie de la fonction", ja: "関数の出力"),
        "Read file": .init(es: "Leer archivo", de: "Datei lesen", fr: "Lire un fichier", ja: "ファイルの読み取り"),
        " (lines {1}–{2})": .init(es: " (líneas {1}–{2})", de: " (Zeilen {1}–{2})", fr: " (lignes {1}–{2})", ja: "（{1}〜{2}行目）"),
        " (from line {1})": .init(es: " (desde la línea {1})", de: " (ab Zeile {1})", fr: " (à partir de la ligne {1})", ja: "（{1}行目から）"),
        " (from line {1}, {2} lines)": .init(
            es: " (desde la línea {1}, {2} líneas)",
            de: " (ab Zeile {1}, {2} Zeilen)",
            fr: " (à partir de la ligne {1}, {2} lignes)",
            ja: "（{1}行目から{2}行）"),
        "(Unknown file)": .init(es: "(Archivo desconocido)", de: "(Unbekannte Datei)", fr: "(Fichier inconnu)", ja: "（不明なファイル）"),
        "Web search": .init(es: "Búsqueda web", de: "Websuche", fr: "Recherche web", ja: "Web検索"),
        "Fetch web page": .init(es: "Leer página web", de: "Webseite abrufen", fr: "Lire une page web", ja: "Webページの取得"),
        "View image": .init(es: "Ver imagen", de: "Bild ansehen", fr: "Afficher une image", ja: "画像の表示"),
        "Generate image": .init(es: "Generar imagen", de: "Bild erzeugen", fr: "Générer une image", ja: "画像の生成"),
        "Saved to": .init(es: "Guardado en", de: "Gespeichert unter", fr: "Enregistré dans", ja: "保存先"),
        "Wait": .init(es: "Esperar", de: "Warten", fr: "Attente", ja: "待機"),
        "Waited {1}": .init(es: "Espera de {1}", de: "{1} gewartet", fr: "Attente de {1}", ja: "{1}待機"),
        "Agent type": .init(es: "Tipo de agente", de: "Agententyp", fr: "Type d’agent", ja: "エージェントの種類"),
        "Collaboration agent · {1}": .init(es: "Agente colaborador · {1}", de: "Kooperationsagent · {1}", fr: "Agent collaborateur · {1}", ja: "協調エージェント · {1}"),
        "Receivers": .init(es: "Destinatarios", de: "Empfänger", fr: "Destinataires", ja: "受信者"),
        "From": .init(es: "De", de: "Von", fr: "De", ja: "送信元"),
        "Parent agent": .init(es: "Agente principal", de: "Übergeordneter Agent", fr: "Agent parent", ja: "親エージェント"),
        "Message from another agent": .init(es: "Mensaje de otro agente", de: "Nachricht eines anderen Agenten", fr: "Message d’un autre agent", ja: "別のエージェントからのメッセージ"),
        "Message from another conversation or sub-agent": .init(
            es: "Mensaje de otra conversación o de un subagente",
            de: "Nachricht aus einer anderen Unterhaltung oder von einem Subagenten",
            fr: "Message d’une autre conversation ou d’un sous-agent",
            ja: "別の会話またはサブエージェントからのメッセージ"),
        "Status notification from another conversation": .init(
            es: "Aviso de estado de otra conversación",
            de: "Statusmeldung aus einer anderen Unterhaltung",
            fr: "Notification d’état d’une autre conversation",
            ja: "別の会話からの状態通知"),
        "Sub-agent finished": .init(es: "Subagente finalizado", de: "Subagent fertig", fr: "Sous-agent terminé", ja: "サブエージェント完了"),
        "Sub-agent {1} finished.": .init(es: "El subagente {1} ha terminado.", de: "Der Subagent {1} ist fertig.", fr: "Le sous-agent {1} a terminé.", ja: "サブエージェント{1}が完了しました。"),
        "Sub-agent interrupted": .init(es: "Subagente interrumpido", de: "Subagent unterbrochen", fr: "Sous-agent interrompu", ja: "サブエージェント中断"),
        "Sub-agent {1} was interrupted.": .init(es: "El subagente {1} se ha interrumpido.", de: "Der Subagent {1} wurde unterbrochen.", fr: "Le sous-agent {1} a été interrompu.", ja: "サブエージェント{1}が中断されました。"),
        "Background task notification": .init(es: "Aviso de tarea en segundo plano", de: "Meldung einer Hintergrundaufgabe", fr: "Notification de tâche en arrière-plan", ja: "バックグラウンドタスクの通知"),
        "System reminder": .init(es: "Recordatorio del sistema", de: "Systemhinweis", fr: "Rappel système", ja: "システムリマインダー"),
        "Notice": .init(es: "Aviso", de: "Hinweis", fr: "Avis", ja: "お知らせ"),
        "Command the user ran in the terminal": .init(
            es: "Comando ejecutado por el usuario en la terminal",
            de: "Vom Benutzer im Terminal ausgeführter Befehl",
            fr: "Commande exécutée par l’utilisateur dans le terminal",
            ja: "ユーザーがターミナルで実行したコマンド"),
        "Command: {1}": .init(es: "Comando: {1}", de: "Befehl: {1}", fr: "Commande\u{A0}: {1}", ja: "コマンド：{1}"),
        "Command output": .init(es: "Salida del comando", de: "Befehlsausgabe", fr: "Sortie de la commande", ja: "コマンド出力"),
        "Local command": .init(es: "Comando local", de: "Lokaler Befehl", fr: "Commande locale", ja: "ローカルコマンド"),
        "Local command: {1}": .init(es: "Comando local: {1}", de: "Lokaler Befehl: {1}", fr: "Commande locale\u{A0}: {1}", ja: "ローカルコマンド：{1}"),
        "Interrupted by user": .init(es: "Interrumpido por el usuario", de: "Vom Benutzer unterbrochen", fr: "Interrompu par l’utilisateur", ja: "ユーザーによる中断"),
        "(Answers) ": .init(es: "(Respuestas) ", de: "(Antworten) ", fr: "(Réponses) ", ja: "（質問への回答）"),
        "[Image]": .init(es: "[Imagen]", de: "[Bild]", fr: "[Image]", ja: "[画像]"),
        "[Image: {1}]": .init(es: "[Imagen: {1}]", de: "[Bild: {1}]", fr: "[Image\u{A0}: {1}]", ja: "[画像：{1}]"),
        "[Image: embedded image, not exported]": .init(
            es: "[Imagen: imagen incrustada, no exportada]",
            de: "[Bild: eingebettetes Bild, nicht exportiert]",
            fr: "[Image\u{A0}: image intégrée, non exportée]",
            ja: "[画像：埋め込み画像、書き出し対象外]"),
        "[Pasted] ": .init(es: "[Pegado] ", de: "[Eingefügt] ", fr: "[Collé] ", ja: "［貼り付け］"),
        "[Pasted content]\n": .init(es: "[Contenido pegado]\n", de: "[Eingefügter Inhalt]\n", fr: "[Contenu collé]\n", ja: "［貼り付けた内容］\n"),
        "\n[End of pasted content]": .init(
            es: "\n[Fin del contenido pegado]",
            de: "\n[Ende des eingefügten Inhalts]",
            fr: "\n[Fin du contenu collé]",
            ja: "\n［貼り付けた内容の終わり］"),
        "Conversation compacted": .init(es: "Conversación compactada", de: "Unterhaltung komprimiert", fr: "Conversation compactée", ja: "会話を圧縮しました"),
        "Conversation compaction summary": .init(es: "Resumen de la conversación compactada", de: "Zusammenfassung der komprimierten Unterhaltung", fr: "Résumé de la conversation compactée", ja: "会話圧縮時の要約"),
        "Context compaction": .init(es: "Compactación del contexto", de: "Kontextkomprimierung", fr: "Compactage du contexte", ja: "コンテキストの圧縮"),
        "The conversation context was compacted; earlier content was replaced by a model summary.": .init(
            es: "Se compactó el contexto de la conversación; el contenido anterior se sustituyó por un resumen del modelo.",
            de: "Der Kontext der Unterhaltung wurde komprimiert; frühere Inhalte wurden durch eine Zusammenfassung des Modells ersetzt.",
            fr: "Le contexte de la conversation a été compacté\u{A0}; le contenu précédent a été remplacé par un résumé du modèle.",
            ja: "会話のコンテキストが圧縮され、以前の内容はモデルによる要約に置き換えられました。"),
        "Trigger": .init(es: "Activación", de: "Auslöser", fr: "Déclencheur", ja: "トリガー"),
        "Automatic": .init(es: "Automática", de: "Automatisch", fr: "Automatique", ja: "自動"),
        "Tokens before compaction": .init(es: "Tokens antes de compactar", de: "Tokens vor der Komprimierung", fr: "Tokens avant le compactage", ja: "圧縮前のトークン数"),
        "Unsupported item: {1}": .init(es: "Elemento no compatible: {1}", de: "Nicht unterstütztes Element: {1}", fr: "Élément non pris en charge\u{A0}: {1}", ja: "未対応の項目：{1}"),

        // MARK: Notes and errors while reading

        "(Untitled)": .init(es: "(Sin título)", de: "(Ohne Titel)", fr: "(Sans titre)", ja: "（無題）"),
        "Old format": .init(es: "Formato antiguo", de: "Altes Format", fr: "Ancien format", ja: "旧形式"),
        "This conversation has nothing to export.": .init(
            es: "Esta conversación no tiene nada que exportar.",
            de: "Diese Unterhaltung enthält nichts zum Exportieren.",
            fr: "Cette conversation ne contient rien à exporter.",
            ja: "この会話には書き出せる内容がありません。"),
        "This conversation is stored in the .pb format of older Antigravity versions, which this tool cannot read, and there is no plain-text log of it on this Mac.": .init(
            es: "Esta conversación está guardada en el formato .pb de versiones antiguas de Antigravity, que esta herramienta no puede leer, y en este Mac no hay ningún registro de texto de ella.",
            de: "Diese Unterhaltung liegt im .pb-Format älterer Antigravity-Versionen vor, das dieses Tool nicht lesen kann, und auf diesem Mac gibt es kein Textprotokoll davon.",
            fr: "Cette conversation est enregistrée au format .pb d’anciennes versions d’Antigravity, que cet outil ne peut pas lire, et ce Mac n’en contient aucun journal en texte brut.",
            ja: "この会話は旧バージョンのAntigravityの.pb形式で保存されています。このツールでは読み取れず、このMacにテキスト形式の記録もありません。"),
        "The content file of sub-agent conversation {1} is not on this Mac; only its name is listed.": .init(
            es: "El archivo de contenido de la conversación del subagente {1} no está en este Mac; solo se indica su nombre.",
            de: "Die Inhaltsdatei der Subagenten-Unterhaltung {1} ist nicht auf diesem Mac; nur ihr Name wird aufgeführt.",
            fr: "Le fichier de contenu de la conversation du sous-agent {1} n’est pas sur ce Mac\u{A0}; seul son nom est indiqué.",
            ja: "サブエージェントの会話{1}の内容ファイルがこのMacにないため、名前だけを表示します。"),
        "No starting step was found for {1} sub-agent(s) (Antigravity kept only the sub-agents' own records); they were placed in the conversation by start time.": .init(
            es: "No se encontró el paso que inició algunos subagentes ({1}), porque Antigravity solo conservó los registros de los propios subagentes; se han colocado en la conversación según su hora de inicio.",
            de: "Für einige Subagenten ({1}) wurde kein startender Schritt gefunden, weil Antigravity nur deren eigene Aufzeichnungen behalten hat; sie wurden nach Startzeit in die Unterhaltung eingeordnet.",
            fr: "L’étape de lancement de certains sous-agents ({1}) est introuvable, car Antigravity n’a conservé que leurs propres enregistrements\u{A0}; ils ont été placés dans la conversation selon leur heure de début.",
            ja: "{1}件のサブエージェントについて、起動したステップが見つかりません（Antigravityにはサブエージェント自身の記録だけが残っています）。開始時刻に従って会話に配置しました。"),
        "Skipped {1} step(s) that could not be decoded.": .init(
            es: "Pasos omitidos porque no se pudieron descodificar: {1}.",
            de: "Übersprungene Schritte, die nicht dekodiert werden konnten: {1}.",
            fr: "Étapes ignorées car impossibles à décoder\u{A0}: {1}.",
            ja: "デコードできない{1}件のステップをスキップしました。"),
        "Skipped unsupported steps: {1}.": .init(
            es: "Pasos no compatibles omitidos: {1}.",
            de: "Nicht unterstützte Schritte übersprungen: {1}.",
            fr: "Étapes non prises en charge ignorées\u{A0}: {1}.",
            ja: "未対応のステップをスキップしました：{1}。"),
        "type {1} ({2})": .init(es: "tipo {1} ({2})", de: "Typ {1} ({2})", fr: "type {1} ({2})", ja: "種類{1}（{2}件）"),
        "{1} sub-agent conversation(s) were not exported because the step that started them was not found.": .init(
            es: "Conversaciones de subagentes no exportadas porque no se encontró el paso que las inició: {1}.",
            de: "Subagenten-Unterhaltungen, die nicht exportiert wurden, weil der startende Schritt fehlt: {1}.",
            fr: "Conversations de sous-agents non exportées, car l’étape qui les a lancées est introuvable\u{A0}: {1}.",
            ja: "起動したステップが見つからないため、{1}件のサブエージェントの会話は書き出しませんでした。"),
        "The conversations of {1} agent(s) started by the Workflow tool were not exported.": .init(
            es: "No se exportaron las conversaciones de los agentes iniciados por la herramienta Workflow: {1}.",
            de: "Die Unterhaltungen der vom Workflow-Tool gestarteten Agenten wurden nicht exportiert: {1}.",
            fr: "Les conversations des agents lancés par l’outil Workflow n’ont pas été exportées\u{A0}: {1}.",
            ja: "Workflowツールが起動した{1}件のエージェントの会話は書き出しませんでした。"),
        "Skipped {1} line(s) that could not be parsed (the file may still be being written).": .init(
            es: "Líneas omitidas porque no se pudieron interpretar: {1} (es posible que el archivo aún se esté escribiendo).",
            de: "Übersprungene Zeilen, die nicht gelesen werden konnten: {1} (die Datei wird möglicherweise noch geschrieben).",
            fr: "Lignes ignorées car illisibles\u{A0}: {1} (le fichier est peut-être en cours d’écriture).",
            ja: "解析できない{1}行をスキップしました（ファイルが書き込み中の可能性があります）。"),
        "Skipped {1} message(s) abandoned after a rewind, matching what the app shows.": .init(
            es: "Mensajes omitidos porque se descartaron al retroceder, igual que en la app: {1}.",
            de: "Übersprungene Nachrichten, die nach dem Zurückspulen verworfen wurden, wie in der App: {1}.",
            fr: "Messages ignorés car abandonnés après un retour en arrière, comme dans l’app\u{A0}: {1}.",
            ja: "巻き戻しで破棄された{1}件のメッセージをスキップしました（アプリの表示と同じです）。"),
        "Could not parse Codex item {1} (type {2}).": .init(
            es: "No se pudo interpretar el elemento de Codex {1} (tipo {2}).",
            de: "Das Codex-Element {1} (Typ {2}) konnte nicht gelesen werden.",
            fr: "Impossible d’interpréter l’élément Codex {1} (type {2}).",
            ja: "Codexの項目{1}（種類：{2}）を解析できませんでした。"),
        "Found the unsupported Codex item type “{1}”; it is exported as raw JSON.": .init(
            es: "Se encontró un tipo de elemento de Codex no compatible («{1}»); se exporta como JSON sin procesar.",
            de: "Nicht unterstützter Codex-Elementtyp „{1}“ gefunden; er wird als unverändertes JSON exportiert.",
            fr: "Type d’élément Codex non pris en charge («\u{A0}{1}\u{A0}»)\u{A0}; il est exporté en JSON brut.",
            ja: "未対応のCodex項目の種類「{1}」が見つかりました。元のJSONのまま書き出します。"),
        "The Codex database does not contain this conversation's content.": .init(
            es: "La base de datos de Codex no contiene el contenido de esta conversación.",
            de: "Die Codex-Datenbank enthält den Inhalt dieser Unterhaltung nicht.",
            fr: "La base de données Codex ne contient pas le contenu de cette conversation.",
            ja: "Codexのデータベースにこの会話の内容がありません。"),
        "The Codex database does not contain this sub-agent's conversation.": .init(
            es: "La base de datos de Codex no contiene la conversación de este subagente.",
            de: "Die Codex-Datenbank enthält die Unterhaltung dieses Subagenten nicht.",
            fr: "La base de données Codex ne contient pas la conversation de ce sous-agent.",
            ja: "Codexのデータベースにこのサブエージェントの会話がありません。"),
        "This conversation was forked from another one and contains only what came after the fork; export the original conversation for the earlier part.": .init(
            es: "Esta conversación se bifurcó de otra y solo contiene lo posterior a la bifurcación; para la parte anterior, exporta la conversación original.",
            de: "Diese Unterhaltung wurde von einer anderen abgezweigt und enthält nur den Teil danach; exportiere für den früheren Teil die ursprüngliche Unterhaltung.",
            fr: "Cette conversation est issue d’une autre et ne contient que la suite\u{A0}; pour la partie précédente, exportez la conversation d’origine.",
            ja: "この会話は別の会話から分岐したもので、分岐後の内容だけが含まれます。分岐前の内容は元の会話から書き出してください。"),
        "The conversations of {1} sub-agent(s) are not in the Codex database; the export lists only their names and paths.": .init(
            es: "Las conversaciones de algunos subagentes ({1}) no están en la base de datos de Codex; la exportación solo indica sus nombres y rutas.",
            de: "Die Unterhaltungen einiger Subagenten ({1}) sind nicht in der Codex-Datenbank; der Export führt nur ihre Namen und Pfade auf.",
            fr: "Les conversations de certains sous-agents ({1}) ne sont pas dans la base de données Codex\u{A0}; l’export n’indique que leurs noms et chemins.",
            ja: "{1}件のサブエージェントの会話がCodexのデータベースにないため、名前とパスだけを書き出します。"),
        "the conversation_summaries table is missing columns: {1}": .init(
            es: "faltan columnas en la tabla conversation_summaries: {1}",
            de: "in der Tabelle conversation_summaries fehlen Spalten: {1}",
            fr: "colonnes manquantes dans la table conversation_summaries\u{A0}: {1}",
            ja: "conversation_summariesテーブルに列がありません：{1}"),
        "the steps table is missing columns: {1}": .init(
            es: "faltan columnas en la tabla steps: {1}",
            de: "in der Tabelle steps fehlen Spalten: {1}",
            fr: "colonnes manquantes dans la table steps\u{A0}: {1}",
            ja: "stepsテーブルに列がありません：{1}"),
        "the threads table is missing columns: {1}": .init(
            es: "faltan columnas en la tabla threads: {1}",
            de: "in der Tabelle threads fehlen Spalten: {1}",
            fr: "colonnes manquantes dans la table threads\u{A0}: {1}",
            ja: "threadsテーブルに列がありません：{1}"),
        "the thread_items table is missing columns: {1}": .init(
            es: "faltan columnas en la tabla thread_items: {1}",
            de: "in der Tabelle thread_items fehlen Spalten: {1}",
            fr: "colonnes manquantes dans la table thread_items\u{A0}: {1}",
            ja: "thread_itemsテーブルに列がありません：{1}"),
        "No data found at {1}. The tool may not be installed, or has never been used on this Mac.": .init(
            es: "No se encontraron datos en {1}. Es posible que la herramienta no esté instalada o que nunca se haya usado en este Mac.",
            de: "Keine Daten unter {1} gefunden. Möglicherweise ist das Tool nicht installiert oder wurde auf diesem Mac noch nie verwendet.",
            fr: "Aucune donnée trouvée dans {1}. L’outil n’est peut-être pas installé ou n’a jamais été utilisé sur ce Mac.",
            ja: "{1}にデータが見つかりません。ツールがインストールされていないか、このMacで一度も使われていない可能性があります。"),
        "{1} was not found. The {2} version on this Mac may be too old to use this database; update and open it once, then refresh.": .init(
            es: "No se encontró {1}. Es posible que la versión de {2} de este Mac sea demasiado antigua para usar esta base de datos; actualízala, ábrela una vez y pulsa Actualizar.",
            de: "{1} wurde nicht gefunden. Die Version von {2} auf diesem Mac ist möglicherweise zu alt für diese Datenbank; aktualisiere und öffne sie einmal und klicke dann auf „Aktualisieren“.",
            fr: "{1} est introuvable. La version de {2} sur ce Mac est peut-être trop ancienne pour utiliser cette base de données\u{A0}; mettez-la à jour, ouvrez-la une fois, puis cliquez sur Actualiser.",
            ja: "{1}が見つかりません。このMacの{2}はこのデータベースを使わない古いバージョンの可能性があります。アップデートして一度開いてから、再読み込みしてください。"),
        "The data format differs from the supported version ({1}). The app may have changed its format in an update; reading stopped to avoid exporting wrong content.": .init(
            es: "El formato de los datos no coincide con la versión compatible ({1}). Es posible que la app lo haya cambiado en una actualización; se detuvo la lectura para no exportar contenido incorrecto.",
            de: "Das Datenformat weicht von der unterstützten Version ab ({1}). Möglicherweise hat die App es bei einem Update geändert; das Lesen wurde gestoppt, um keine falschen Inhalte zu exportieren.",
            fr: "Le format des données diffère de la version prise en charge ({1}). L’app l’a peut-être modifié lors d’une mise à jour\u{A0}; la lecture a été arrêtée pour éviter d’exporter un contenu erroné.",
            ja: "データ形式が対応バージョンと異なります（{1}）。アプリのアップデートで形式が変わった可能性があります。誤った内容の書き出しを防ぐため、読み取りを中止しました。"),
        "Read failed: {1}": .init(es: "Error de lectura: {1}", de: "Lesen fehlgeschlagen: {1}", fr: "Échec de la lecture\u{A0}: {1}", ja: "読み取りに失敗しました：{1}"),
        "Internal error: the conversation belongs to another source.": .init(
            es: "Error interno: la conversación pertenece a otro origen.",
            de: "Interner Fehler: Die Unterhaltung gehört zu einer anderen Quelle.",
            fr: "Erreur interne\u{A0}: la conversation appartient à une autre source.",
            ja: "内部エラー：この会話は別のソースのものです。"),
        "Could not copy {1}: {2}": .init(es: "No se pudo copiar {1}: {2}", de: "{1} konnte nicht kopiert werden: {2}", fr: "Impossible de copier {1}\u{A0}: {2}", ja: "{1}をコピーできませんでした：{2}"),
        "Could not open {1}": .init(es: "No se pudo abrir {1}", de: "{1} konnte nicht geöffnet werden", fr: "Impossible d’ouvrir {1}", ja: "{1}を開けませんでした"),
        "Could not open the database {1}: {2}": .init(
            es: "No se pudo abrir la base de datos {1}: {2}",
            de: "Die Datenbank {1} konnte nicht geöffnet werden: {2}",
            fr: "Impossible d’ouvrir la base de données {1}\u{A0}: {2}",
            ja: "データベース{1}を開けませんでした：{2}"),
        "Database query failed: {1}": .init(
            es: "Error en la consulta a la base de datos: {1}",
            de: "Datenbankabfrage fehlgeschlagen: {1}",
            fr: "Échec de la requête à la base de données\u{A0}: {1}",
            ja: "データベースの照会に失敗しました：{1}"),
        "Error while reading the database: {1}": .init(
            es: "Error al leer la base de datos: {1}",
            de: "Fehler beim Lesen der Datenbank: {1}",
            fr: "Erreur lors de la lecture de la base de données\u{A0}: {1}",
            ja: "データベースの読み取り中にエラーが発生しました：{1}"),
        "No reader is available for this source.": .init(
            es: "No hay ningún lector disponible para este origen.",
            de: "Für diese Quelle ist kein Lesemodul verfügbar.",
            fr: "Aucun module de lecture n’est disponible pour cette source.",
            ja: "このソースの読み取りモジュールがありません。"),

        // MARK: Main window

        "Session History Exporter": .init(es: "Exportador de conversaciones", de: "Chatverlauf-Exporter", fr: "Exportateur de conversations", ja: "会話履歴エクスポーター"),
        "Sources": .init(es: "Orígenes", de: "Quellen", fr: "Sources", ja: "ソース"),
        "Conversations": .init(es: "Conversaciones", de: "Unterhaltungen", fr: "Conversations", ja: "会話"),
        "Search names or folders": .init(es: "Buscar nombres o carpetas", de: "Namen oder Ordner suchen", fr: "Rechercher un nom ou un dossier", ja: "名前またはフォルダを検索"),
        "Show Archived": .init(es: "Mostrar archivadas", de: "Archivierte anzeigen", fr: "Afficher les archives", ja: "アーカイブ済みを表示"),
        "Show or hide archived conversations": .init(
            es: "Mostrar u ocultar las conversaciones archivadas",
            de: "Archivierte Unterhaltungen ein- oder ausblenden",
            fr: "Afficher ou masquer les conversations archivées",
            ja: "アーカイブ済みの会話を表示または非表示"),
        "Archived": .init(es: "Archivada", de: "Archiviert", fr: "Archivée", ja: "アーカイブ済み"),
        "Refresh": .init(es: "Actualizar", de: "Aktualisieren", fr: "Actualiser", ja: "再読み込み"),
        "Reload the conversation list and the open conversation (⌘R)": .init(
            es: "Volver a cargar la lista y la conversación abierta (⌘R)",
            de: "Liste und geöffnete Unterhaltung neu laden (⌘R)",
            fr: "Recharger la liste et la conversation ouverte (⌘R)",
            ja: "会話リストと開いている会話を再読み込み（⌘R）"),
        "Loading conversations…": .init(es: "Cargando conversaciones…", de: "Unterhaltungen werden geladen …", fr: "Chargement des conversations…", ja: "会話リストを読み込み中…"),
        "Could Not Read Conversations": .init(
            es: "No se pudieron leer las conversaciones",
            de: "Unterhaltungen konnten nicht gelesen werden",
            fr: "Impossible de lire les conversations",
            ja: "会話リストを読み取れませんでした"),
        "No Conversations": .init(es: "No hay conversaciones", de: "Keine Unterhaltungen", fr: "Aucune conversation", ja: "会話がありません"),
        "No Matching Conversations": .init(es: "Ninguna conversación coincide", de: "Keine passenden Unterhaltungen", fr: "Aucune conversation correspondante", ja: "一致する会話がありません"),
        "No Conversation Selected": .init(es: "Ninguna conversación seleccionada", de: "Keine Unterhaltung ausgewählt", fr: "Aucune conversation sélectionnée", ja: "会話が選択されていません"),
        "Choose a conversation in the middle list, then check the messages to export here.": .init(
            es: "Elige una conversación en la lista central y marca aquí los mensajes que quieras exportar.",
            de: "Wähle in der mittleren Liste eine Unterhaltung und markiere hier die Nachrichten für den Export.",
            fr: "Choisissez une conversation dans la liste du milieu, puis cochez ici les messages à exporter.",
            ja: "中央のリストで会話を選ぶと、書き出すメッセージをここで選択できます。"),
        "Loading conversation…": .init(es: "Cargando la conversación…", de: "Unterhaltung wird geladen …", fr: "Chargement de la conversation…", ja: "会話を読み込み中…"),
        "Could Not Read This Conversation": .init(
            es: "No se pudo leer esta conversación",
            de: "Unterhaltung konnte nicht gelesen werden",
            fr: "Impossible de lire cette conversation",
            ja: "この会話を読み取れませんでした"),
        "All": .init(es: "Todo", de: "Alle", fr: "Tout", ja: "すべて"),
        "Questions Only": .init(es: "Preguntas", de: "Nur Fragen", fr: "Questions", ja: "質問のみ"),
        "Answers Only": .init(es: "Respuestas", de: "Nur Antworten", fr: "Réponses", ja: "回答のみ"),
        "None": .init(es: "Nada", de: "Keine", fr: "Aucun", ja: "選択解除"),
        "Invert": .init(es: "Invertir", de: "Umkehren", fr: "Inverser", ja: "反転"),
        "Shift-click to check or uncheck a range of rows": .init(
            es: "Haz clic con Mayús para marcar o desmarcar varias filas seguidas",
            de: "Mit Umschalt-Klick mehrere Zeilen hintereinander markieren oder abwählen",
            fr: "Maj-clic pour cocher ou décocher plusieurs lignes à la suite",
            ja: "Shiftキーを押しながらクリックすると、連続した行をまとめて選択または解除できます"),
        "(No text)": .init(es: "(Sin texto)", de: "(Kein Text)", fr: "(Aucun texte)", ja: "（テキストなし）"),
        "Collapse": .init(es: "Contraer", de: "Einklappen", fr: "Réduire", ja: "折りたたむ"),
        "Show full content": .init(es: "Mostrar todo el contenido", de: "Vollständigen Inhalt anzeigen", fr: "Afficher tout le contenu", ja: "内容をすべて表示"),
        "Sub-agent conversation: {1} items (exported in full)": .init(
            es: "Conversación del subagente: {1} elementos (se exporta completa)",
            de: "Subagenten-Unterhaltung: {1} Elemente (wird vollständig exportiert)",
            fr: "Conversation du sous-agent\u{A0}: {1} éléments (exportée en entier)",
            ja: "サブエージェントの会話：{1}件（すべて書き出されます）"),
        "… {1} more items not shown (included in the export)": .init(
            es: "… {1} elementos más sin mostrar (se incluyen en la exportación)",
            de: "… {1} weitere Elemente nicht angezeigt (im Export enthalten)",
            fr: "… {1} autres éléments non affichés (inclus dans l’export)",
            ja: "…ほか{1}件は表示していません（書き出しには含まれます）"),
        "\n… (preview truncated)": .init(es: "\n… (vista previa recortada)", de: "\n… (Vorschau gekürzt)", fr: "\n… (aperçu tronqué)", ja: "\n…（プレビューを省略）"),

        // MARK: Export bar

        "Select all or none": .init(es: "Seleccionar todo o nada", de: "Alle oder keine auswählen", fr: "Tout sélectionner ou désélectionner", ja: "すべて選択または選択解除"),
        "Content": .init(es: "Contenido", de: "Inhalt", fr: "Contenu", ja: "内容"),
        "Choose whether to export reasoning, tool calls, file changes, sub-agents and system messages": .init(
            es: "Elige si se exportan el razonamiento, las llamadas a herramientas, los cambios en archivos, los subagentes y los mensajes del sistema",
            de: "Festlegen, ob Denkprozess, Tool-Aufrufe, Dateiänderungen, Subagenten und Systemmeldungen exportiert werden",
            fr: "Choisir d’exporter ou non le raisonnement, les appels d’outils, les modifications de fichiers, les sous-agents et les messages système",
            ja: "推論、ツール呼び出し、ファイルの変更、サブエージェント、システムメッセージを書き出すかどうかを選択"),
        "Also Export": .init(es: "Exportar también", de: "Zusätzlich exportieren", fr: "Exporter aussi", ja: "一緒に書き出す内容"),
        "Tool Output Limit": .init(es: "Límite de la salida de herramientas", de: "Obergrenze für Tool-Ausgaben", fr: "Limite des sorties d’outils", ja: "ツール出力の長さの上限"),
        "{1} characters each": .init(es: "{1} caracteres cada una", de: "Je {1} Zeichen", fr: "{1} caractères chacune", ja: "1件あたり{1}文字"),
        "No limit": .init(es: "Sin límite", de: "Keine Obergrenze", fr: "Aucune limite", ja: "制限なし"),
        "Format": .init(es: "Formato", de: "Format", fr: "Format", ja: "形式"),
        "Export…": .init(es: "Exportar…", de: "Exportieren …", fr: "Exporter…", ja: "書き出す…"),
        "Exported: {1}": .init(es: "Exportado: {1}", de: "Exportiert: {1}", fr: "Exporté\u{A0}: {1}", ja: "書き出しました：{1}"),
        "Export failed: {1}": .init(es: "Error al exportar: {1}", de: "Export fehlgeschlagen: {1}", fr: "Échec de l’exportation\u{A0}: {1}", ja: "書き出しに失敗しました：{1}"),
        "Show in Finder": .init(es: "Mostrar en el Finder", de: "Im Finder anzeigen", fr: "Afficher dans le Finder", ja: "Finderに表示"),

        // MARK: Settings

        "Language": .init(es: "Idioma", de: "Sprache", fr: "Langue", ja: "言語"),
        "Interface language": .init(es: "Idioma de la interfaz", de: "Sprache der Oberfläche", fr: "Langue de l’interface", ja: "表示言語"),
        "System ({1})": .init(es: "Sistema ({1})", de: "System ({1})", fr: "Système ({1})", ja: "システムに合わせる（{1}）"),
        "Text in the app and labels in exported files switch right away.": .init(
            es: "Los textos de la app y las etiquetas de los archivos exportados cambian al instante.",
            de: "Texte in der App und Beschriftungen in exportierten Dateien werden sofort umgestellt.",
            fr: "Les textes de l’app et les libellés des fichiers exportés changent immédiatement.",
            ja: "アプリ内のテキストと書き出したファイルのラベルは、すぐに切り替わります。"),
        "The menu bar, window titles and other text provided by macOS switch to {1} after you reopen the app.": .init(
            es: "La barra de menús, los títulos de las ventanas y otros textos de macOS aparecerán en este idioma cuando vuelvas a abrir la app: {1}.",
            de: "Menüleiste, Fenstertitel und andere Texte von macOS erscheinen nach dem erneuten Öffnen der App in dieser Sprache: {1}.",
            fr: "La barre des menus, les titres des fenêtres et les autres textes fournis par macOS s’afficheront dans cette langue à la réouverture de l’app\u{A0}: {1}.",
            ja: "メニューバーやウインドウのタイトルなどmacOSが表示するテキストは、アプリを開き直すと{1}に切り替わります。"),
        "App Icon": .init(es: "Icono de la app", de: "App-Symbol", fr: "Icône de l’app", ja: "アプリアイコン"),
        "Default": .init(es: "Predeterminado", de: "Standard", fr: "Par défaut", ja: "デフォルト"),
        "The Dock updates right away; Finder and Launchpad may take a moment. Choose “{1}” to restore the built-in icon.": .init(
            es: "El Dock se actualiza al instante; el Finder y Launchpad pueden tardar un momento. Elige «{1}» para recuperar el icono original.",
            de: "Das Dock wird sofort aktualisiert; Finder und Launchpad brauchen eventuell einen Moment. Mit „{1}“ stellst du das ursprüngliche Symbol wieder her.",
            fr: "Le Dock est mis à jour immédiatement\u{A0}; le Finder et le Launchpad peuvent prendre un moment. Choisissez «\u{A0}{1}\u{A0}» pour rétablir l’icône d’origine.",
            ja: "Dockにはすぐに反映されます。FinderとLaunchpadは少し時間がかかる場合があります。「{1}」を選ぶと元のアイコンに戻ります。"),
        "Could not change the icon on the app file (writing to {1} may not be allowed). The Dock shows the new icon only while the app is open.": .init(
            es: "No se pudo cambiar el icono del archivo de la app (es posible que no haya permiso para escribir en {1}). El Dock solo muestra el icono nuevo mientras la app está abierta.",
            de: "Das Symbol der App-Datei konnte nicht geändert werden (möglicherweise fehlt die Schreibberechtigung für {1}). Das Dock zeigt das neue Symbol nur, solange die App geöffnet ist.",
            fr: "Impossible de modifier l’icône du fichier de l’app (l’écriture dans {1} n’est peut-être pas autorisée). Le Dock n’affiche la nouvelle icône que lorsque l’app est ouverte.",
            ja: "アプリファイルのアイコンを変更できませんでした（{1}への書き込みが許可されていない可能性があります）。新しいアイコンは、アプリを開いている間だけDockに表示されます。"),
        "Graphite Export": .init(es: "Grafito", de: "Graphit", fr: "Graphite", ja: "グラファイト"),
        "Chat to Document": .init(es: "Chat a documento", de: "Chat zu Dokument", fr: "Chat en document", ja: "チャットから書類"),
        "Timeline Select": .init(es: "Cronología", de: "Zeitleiste", fr: "Chronologie", ja: "タイムライン"),
        "Mono Layers": .init(es: "Capas mono", de: "Mono-Ebenen", fr: "Calques mono", ja: "モノクロレイヤー"),
        "Gray, chat bubble and blue download arrow": .init(
            es: "Gris, burbuja de chat y flecha de descarga azul",
            de: "Grau, Sprechblase und blauer Download-Pfeil",
            fr: "Gris, bulle de discussion et flèche de téléchargement bleue",
            ja: "グレーの背景、吹き出しと青いダウンロード矢印"),
        "Blue, white document with a chat mark": .init(
            es: "Azul, documento blanco con un símbolo de chat",
            de: "Blau, weißes Dokument mit Chat-Symbol",
            fr: "Bleu, document blanc avec un symbole de discussion",
            ja: "青い背景、チャットマーク付きの白い書類"),
        "Light gray message timeline, orange dots mark a range": .init(
            es: "Cronología de mensajes en gris claro, los puntos naranjas marcan la selección",
            de: "Hellgraue Nachrichten-Zeitleiste, orangefarbene Punkte markieren die Auswahl",
            fr: "Chronologie de messages gris clair, les points orange marquent la sélection",
            ja: "薄いグレーのメッセージタイムライン、オレンジの点が選択範囲を示す"),
        "Gray, black and white bubbles with a teal arrow": .init(
            es: "Gris, burbujas blanca y negra con una flecha verde azulada",
            de: "Grau, schwarze und weiße Sprechblase mit blaugrünem Pfeil",
            fr: "Gris, bulles noire et blanche avec une flèche bleu-vert",
            ja: "グレーの背景、白と黒の吹き出しと青緑の矢印"),
    ]
}
