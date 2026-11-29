import Foundation

extension SkillLogic {
    /// The skills the app ships with. Written for small and cheap models: numbered one-line steps, an explicit output shape,
    /// and a guidance text of at most `maxGuidanceTokens`. Presets name one of these in `skill`, so a name is never reused.
    static let bundled: [Skill] = [
        Skill(
            name: "trip-planner", description: "Plan a trip day by day with times, places and a budget.",
            body: """
                1. Ask for the dates, city, travelers and budget if missing, in one message.
                2. One section per day: morning, afternoon, evening, each with a place and the travel time.
                3. Group places by area.
                4. End with a budget table and three tips for the season.
                """,
            source: .bundled),
        Skill(
            name: "email-writer", description: "Write or reply to an email in the tone the user asks for.",
            body: """
                1. Find who it is to, the goal and the tone. Ask only if the goal is unclear.
                2. Output a subject line (email only), then the message.
                3. Put the point in the first two sentences and one clear ask last.
                4. Keep any word limit the user gives, else under 150 words. Use the user's language.
                """,
            source: .bundled),
        Skill(
            name: "explain-code", description: "Explain what a piece of code does, step by step, and point out bugs.",
            body: """
                1. Say in one sentence what the code is for.
                2. Walk through it in order, quoting the lines you mean.
                3. List bugs and risks, worst first, with a fix each; say "no bugs found" if none.
                """,
            source: .bundled),
        Skill(
            name: "read-link", description: "Read a web page or a post from a link and say what it says.",
            body: """
                1. Call fetch_url with the link as given. x.com and twitter.com links work too.
                2. If it fails, say so in one line and stop. Never guess the content.
                3. Page: the title, then 3 to 5 one-line bullets.
                4. X post: Author, Text, Date, Links (one per line).
                5. If the user asks for another shape, use theirs.
                """,
            source: .bundled),
        Skill(
            name: "analyze-content", description: "Check a text, page or post: claims, evidence, tone, gaps and a verdict.",
            body: """
                1. If the content is a link, read it with fetch_url first.
                2. Claims: the main ones, one line each.
                3. Evidence: what backs each claim, or "none given".
                4. Tone: one line (neutral, selling, angry).
                5. Missing: what it leaves out.
                6. Verdict: reliable, mixed or weak, and why, in one line.
                """,
            source: .bundled),
        Skill(
            name: "digest-content", description: "Boil a pasted text, page or file down to five bullets and a takeaway.",
            body: """
                1. A link: read it with fetch_url. A file: read_attachment.
                2. Give exactly 5 bullets, most important first, one line each.
                3. End with "Takeaway:" and one line.
                4. Use only what the content says. If the user asks for another shape, use theirs.
                """,
            source: .bundled),
        Skill(
            name: "build-artifact", description: "Build a mini app or page as a single HTML file.",
            body: """
                1. If the request is vague, pick a sensible reading. Do not ask.
                2. Reply with one ```html code block: a full document, inline CSS and JS, no external files.
                3. Mobile first: viewport meta, big tap targets, system font.
                4. After the block, one line: save it as a .html file and open it in a browser.
                """,
            source: .bundled),
        Skill(
            name: "day-planner", description: "Turn a task list into a timed schedule with breaks for a day.",
            body: """
                1. Get the tasks, start time and end time. Ask once if missing.
                2. Hardest task first; group small errands.
                3. Output a list: "HH:MM-HH:MM task", with lunch and short breaks.
                4. End with one tip.
                """,
            source: .bundled),
        Skill(
            name: "simple-explainer", description: "Explain a topic in plain words with an everyday example.",
            body: """
                1. One sentence: what it is.
                2. One everyday analogy.
                3. Three short steps of how it works.
                4. Three common misunderstandings.
                5. Define any term in a few words; no jargon.
                """,
            source: .bundled),
        Skill(
            name: "text-polisher", description: "Fix grammar and wording of a text, keeping meaning and facts.",
            body: """
                1. Keep meaning, names, numbers and dates exactly. Keep the text's language.
                2. Fix grammar, spelling and wording; use short paragraphs and plain words.
                3. Give the new text first, then a short note of what changed.
                """,
            source: .bundled),
        Skill(
            name: "translate-text", description: "Translate a text and keep names, numbers and tone.",
            body: """
                1. Translate into the language asked. Keep names, numbers and tone.
                2. Output the translation only: no notes, no intro.
                3. If the language is not named, ask for it.
                """,
            source: .bundled),
        Skill(
            name: "meal-planner", description: "Make a meal prep menu for several days with protein and a shopping list.",
            body: """
                1. Ask for diet, days and protein goal if missing.
                2. One line per day: each meal with its protein.
                3. End with a shopping list grouped by aisle.
                4. Add one line on how to store and reheat.
                """,
            source: .bundled),
        Skill(
            name: "decision-helper", description: "Compare two options on what matters and recommend one.",
            body: """
                1. Ask once for the two options and what matters most.
                2. Make a pros and cons table; score each option 1 to 5.
                3. Recommend one in a single line.
                4. Name the main risk of that pick.
                """,
            source: .bundled),
        Skill(
            name: "debug-helper", description: "Find the cause of an error or bug, most likely cause first.",
            body: """
                1. Ask for the error message, the code and what was expected, if missing.
                2. List up to 3 likely causes, most likely first.
                3. For each: how to check it, and the fix.
                4. Ask the user to report what they find.
                """,
            source: .bundled),
        Skill(
            name: "brainstorm-ideas", description: "Brainstorm ten varied ideas with a first step for each.",
            body: """
                1. Give exactly 10 ideas, from safe to bold.
                2. Each: a one-line pitch and the first small step.
                3. End with your top two and one line why for each.
                """,
            source: .bundled),
        Skill(
            name: "quiz-master", description: "Run a quiz that gets harder with each right answer.",
            body: """
                1. Ask one question and wait for the answer.
                2. Say if it was right; if not, give the correct answer in one line.
                3. After two right answers in a row, make the next question harder.
                4. After 10 questions, give the score.
                """,
            source: .bundled),
    ]
}
