class CompaniesController < ApplicationController
  before_action :require_admin
  before_action :set_company, only: %i[show edit update destroy]

  def index
    @companies = Company.order(:name)
  end

  def show
  end

  def new
    @company = Company.new
  end

  def create
    @company = Company.new(company_params)
    if @company.save
      redirect_to companies_path, notice: "Company '#{@company.name}' was created."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @company.update(company_params)
      redirect_to companies_path, notice: "Company '#{@company.name}' was updated."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @company.destroy
    redirect_to companies_path, notice: "Company was deleted.", status: :see_other
  end

  private

  def set_company
    @company = Company.find(params[:id])
  end

  def company_params
    params.require(:company).permit(:name, :payroll_cutoff, :bank_name, :hr_contact, :notes, :active, :brand_color)
  end
end
