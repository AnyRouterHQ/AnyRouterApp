import Foundation
import Testing
@testable import AnyRouter

/// A sheet artifact shows as a table on the device. A cell the app misreads shows a wrong number to the reader, and a
/// file that is not a sheet must fall back to its source instead of an empty table.
struct ArtifactTableLogicTests {
    @Test func tabsBecomeTablesOfTextWithEvenRows() throws {
        let file = ##"""
            {"version":1,"title":"Prices","tabs":[
             {"id":"prices","name":"Prices","columns":[{"width":220}],
              "rows":[["Model","Input / 1M","Free"],["openai/gpt-5",1.25,false],["Average","=AVERAGE(B2:B2)"],"not a row"]},
             {"rows":[]},
             {"name":"No rows"}]}
            """##
        let tables = try #require(ArtifactTableLogic.tabs(from: Data(file.utf8)))
        #expect(tables.map(\.name) == ["Prices", "Sheet 2"], "a tab without rows is left out, one without a name gets one")
        #expect(tables.map(\.id) == ["0", "1"])
        #expect(tables[0].rows == [
            ["Model", "Input / 1M", "Free"], ["openai/gpt-5", "1.25", "false"], ["Average", "=AVERAGE(B2:B2)", ""], ["", "", ""],
        ])
        #expect(tables[1].rows.isEmpty)
    }

    @Test func aFileThatIsNotASheetGivesNoTables() {
        for text in ["", "not json", "[]", ##"{"tabs":"none"}"##, ##"{"tabs":[]}"##, ##"{"tabs":[{"name":"x"}]}"##] {
            #expect(ArtifactTableLogic.tabs(from: Data(text.utf8)) == nil, "\(text)")
        }
    }

    @Test func aCellReadsAsTheReaderWouldWriteIt() {
        #expect(ArtifactTableLogic.text(.string("Model")) == "Model")
        #expect(ArtifactTableLogic.text(.number(10)) == "10", "a whole number has no .0")
        #expect(ArtifactTableLogic.text(.number(-3)) == "-3")
        #expect(ArtifactTableLogic.text(.number(1.25)) == "1.25")
        #expect(ArtifactTableLogic.text(.number(1e20)) == "1e+20", "too large for an integer, so it is not forced into one")
        #expect(ArtifactTableLogic.text(.bool(true)) == "true" && ArtifactTableLogic.text(.bool(false)) == "false")
        #expect(ArtifactTableLogic.text(.null) == "" && ArtifactTableLogic.text(.array([])) == "" && ArtifactTableLogic.text(.object([:])) == "")
    }
}
