class Company < ApplicationRecord
  has_paper_trail

  scope :active, -> { where(active: true) }

  validates :name, presence: true, uniqueness: { case_sensitive: false }

  before_validation :normalize_name

  # Employees are still linked by the `company` string (which also keys the Excel
  # template + logo). This convenience association lets a Company reach its staff.
  def employees
    Employee.where(company: name)
  end

  def employee_count
    employees.count
  end

  private

  def normalize_name
    self.name = name.strip if name.present?
  end
end
