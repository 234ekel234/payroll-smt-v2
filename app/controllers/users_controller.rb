class UsersController < ApplicationController
  before_action :require_admin
  before_action :set_user, only: %i[edit update destroy]

  def index
    @users = User.order(:email_address)
  end

  def new
    @user = User.new
  end

  def create
    @user = User.new(user_params)
    if @user.save
      redirect_to users_path, notice: "User '#{@user.email_address}' was created."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    # Blank password fields mean "leave password unchanged".
    attrs = user_params
    if attrs[:password].blank?
      attrs = attrs.except(:password, :password_confirmation)
    end

    if demoting_last_admin?(attrs[:role])
      redirect_to users_path, alert: "Can't remove the last admin." and return
    end

    if @user.update(attrs)
      redirect_to users_path, notice: "User '#{@user.email_address}' was updated."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    if @user == current_user
      redirect_to users_path, alert: "You can't delete your own account." and return
    end
    if @user.admin? && User.admin.count <= 1
      redirect_to users_path, alert: "Can't delete the last admin." and return
    end

    @user.destroy
    redirect_to users_path, notice: "User was deleted.", status: :see_other
  end

  private

  def set_user
    @user = User.find(params[:id])
  end

  # True if this change would strip admin from the only remaining admin.
  def demoting_last_admin?(new_role)
    return false unless @user.admin?
    return false if new_role.blank? || new_role == "admin"

    User.admin.count <= 1
  end

  def user_params
    params.require(:user).permit(:name, :email_address, :role, :password, :password_confirmation)
  end
end
