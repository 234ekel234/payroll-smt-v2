require "test_helper"

class ExcelSummaryGeneratorTest < ActiveSupport::TestCase
  def make_payroll(company, name, person_id)
    emp = Employee.create!(name: name, person_id: person_id, company: company,
                           basic_rate: 500, status_of_employment: "Regular")
    Payroll.create!(employee: emp, start_date: Date.new(2026, 5, 1), end_date: Date.new(2026, 5, 15),
                    daily_rate: 500, days_worked: 10, gross_pay: 5000, net_pay: 4500,
                    total_deductions: 500, status: "draft")
  end

  test "produces one worksheet per company, named after the company" do
    p1 = make_payroll("Alpha Corp", "A One", "SUMA1")
    p2 = make_payroll("Beta Inc",  "B Two", "SUMB1")
    p3 = make_payroll("Alpha Corp", "A Two", "SUMA2")

    wb = ExcelSummaryGenerator.new([ p1, p2, p3 ], "May 2026", "ALL COMPANIES").generate
    names = wb.worksheets.map(&:sheet_name)

    assert_equal %w[Alpha\ Corp Beta\ Inc], names.sort
    # template helper sheets are dropped
    assert_not_includes names, "EMPLOYEE IDS"
    assert_not_includes names, "Sheet2"
    assert_not_includes names, "FINAL PAYROLL SUMMARY"
  end

  test "single company yields a single tab" do
    p1 = make_payroll("Solo Co", "S One", "SUMS1")
    wb = ExcelSummaryGenerator.new([ p1 ], "May 2026", "Solo Co").generate
    assert_equal [ "Solo Co" ], wb.worksheets.map(&:sheet_name)
  end

  test "header anchor cell shows the company name (not the COMPANY placeholder) with preserved style" do
    p1 = make_payroll("Pharmacare", "P One", "SUMH1")
    sheet = ExcelSummaryGenerator.new([ p1 ], "May 1-15", "Pharmacare").generate[0]

    anchor = sheet[1][1] # B2 — the visible (merged-cell) anchor
    assert_equal "PHARMACARE", anchor.value
    assert_equal 91, anchor.style_index, "template header style must be preserved"
    assert_equal "Period: May 1-15", sheet[3][1].value
  end

  test "hiding inactive columns keeps the workbook valid and the essentials visible" do
    # All-zero deductions => maximum column hiding.
    p1 = make_payroll("Hide Co", "H One", "SUMHD1")

    wb = ExcelSummaryGenerator.new([ p1 ], "May 2026", "Hide Co").generate
    sheet = wb.worksheets.first

    # 1) Something actually got hidden.
    hidden = ExcelSummaryGenerator::COL.count { |_k, idx| sheet.cols.get_range(idx - 1)&.hidden }
    assert_operator hidden, :>, 50, "expected many zero deduction columns to hide"

    # 2) The always-show columns are never hidden.
    %i[name gross_pay total_deductions net_pay].each do |key|
      col0 = ExcelSummaryGenerator::COL[key] - 1
      refute sheet.cols.get_range(col0)&.hidden, "#{key} must stay visible"
    end

    # 3) Header company name + approver footer survive.
    assert_equal "HIDE CO", sheet[1][1].value
    footer = sheet.map { |row| row&.cells&.map { |c| c&.value.to_s } }.flatten
    assert_includes footer, "Administrative Head"

    # 4) The output still re-parses as a valid xlsx.
    reparsed = RubyXL::Parser.parse_buffer(StringIO.new(wb.stream.read))
    assert_equal 1, reparsed.worksheets.size
  end

  test "combined mode puts every company on a single sheet" do
    p1 = make_payroll("Alpha Corp", "A One", "SUMC1")
    p2 = make_payroll("Beta Inc",  "B Two", "SUMC2")

    wb = ExcelSummaryGenerator.new([ p1, p2 ], "May 2026", "Multiple Companies", combined: true).generate

    assert_equal [ "Multiple Companies" ], wb.worksheets.map(&:sheet_name)

    # Both employees appear on the one sheet.
    values = wb[0].map { |row| row&.cells&.map { |c| c&.value.to_s } }.flatten
    assert_includes values, "A One"
    assert_includes values, "B Two"
  end

  test "long company names are truncated to Excel's 31-char limit and stay unique" do
    long = "Southern Mindoro Traders and Builders Depot" # 43 chars
    p1 = make_payroll(long, "L One", "SUML1")
    wb = ExcelSummaryGenerator.new([ p1 ], "May 2026", long).generate
    name = wb.worksheets.first.sheet_name
    assert_operator name.length, :<=, 31
  end

  test "approver footer is anchored in a visible column" do
    p1 = make_payroll("Footer Co", "F One", "SUMF1")
    wb = ExcelSummaryGenerator.new([ p1 ], "May 2026", "Footer Co").generate
    sheet = wb.worksheets.first

    anchor_col0 = ExcelSummaryGenerator::COL[:gross_pay] - 1
    prep_row = (9..60).find { |r| sheet.sheet_data[r]&.[](1)&.value.to_s == "Prepared By:" }
    assert prep_row, "footer should be present"

    # The 'Approved & Released By' block must live in a column that is NOT hidden,
    # otherwise the whole right-side footer disappears.
    range = sheet.cols.get_range(anchor_col0)
    assert_not_equal true, range&.hidden, "footer anchor column must stay visible"
    assert_match(/Approved/, sheet.sheet_data[prep_row][anchor_col0].value.to_s)

    # Footer font size
    assert_equal ExcelSummaryGenerator::FOOTER_FONT_SIZE,
                 sheet.sheet_data[prep_row][1].font_size.to_i
    assert_equal ExcelSummaryGenerator::FOOTER_FONT_SIZE,
                 sheet.sheet_data[prep_row][anchor_col0].font_size.to_i
  end

  test "reimbursements populate their column and the TOTAL row" do
    p1 = make_payroll("Reimb Co", "RB One", "SUMRB1")
    p1.payroll_deductions.create!(category: :reimbursement, label: "Transport", amount: 150, note: "Reimbursement")
    p2 = make_payroll("Reimb Co", "RB Two", "SUMRB2")
    p2.payroll_deductions.create!(category: :reimbursement, label: "Supplies", amount: 50, note: "Reimbursement")

    sheet = ExcelSummaryGenerator.new([ p1, p2 ], "May 2026", "Reimb Co").generate.worksheets.first
    col0 = ExcelSummaryGenerator::COL[:reimbursements] - 1

    values = (0..20).map { |r| sheet.sheet_data[r]&.[](col0)&.value }.compact
    assert_includes values, 150.0
    assert_includes values, 50.0
    assert_includes values, 200.0, "TOTAL row should sum the reimbursements column"
  end

  test "generated workbook re-parses as valid xlsx" do
    p1 = make_payroll("Reparse Co", "R One", "SUMR1")
    wb = ExcelSummaryGenerator.new([ p1 ], "May 2026", "Reparse Co").generate
    io = StringIO.new(wb.stream.read)
    reparsed = RubyXL::Parser.parse_buffer(io)
    assert_equal [ "Reparse Co" ], reparsed.worksheets.map(&:sheet_name)
  end
end
