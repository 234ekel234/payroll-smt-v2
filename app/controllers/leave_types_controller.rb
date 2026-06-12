class LeaveTypesController < ApplicationController
  before_action :require_admin, only: %i[new create edit update destroy]
  before_action :set_leave_type, only: %i[show edit update destroy]

  # GET /leave_types
  def index
    @leave_types = LeaveType.ordered
  end

  # GET /leave_types/1
  def show
  end

  # GET /leave_types/new
  def new
    @leave_type = LeaveType.new
  end

  # GET /leave_types/1/edit
  def edit
  end

  # POST /leave_types
  def create
    @leave_type = LeaveType.new(leave_type_params)

    if @leave_type.save
      redirect_to leave_types_path, notice: "Leave type was successfully created."
    else
      render :new, status: :unprocessable_entity
    end
  end

  # PATCH/PUT /leave_types/1
  def update
    if @leave_type.update(leave_type_params)
      redirect_to leave_types_path, notice: "Leave type was successfully updated.", status: :see_other
    else
      render :edit, status: :unprocessable_entity
    end
  end

  # DELETE /leave_types/1
  def destroy
    @leave_type.destroy!
    redirect_to leave_types_path, notice: "Leave type was successfully deleted.", status: :see_other
  end

  private

  def set_leave_type
    @leave_type = LeaveType.find(params.expect(:id))
  end

  def leave_type_params
    params.expect(leave_type: [
      :name, :code, :paid, :requires_approval,
      :default_annual_credits, :color, :active, :description
    ])
  end
end
