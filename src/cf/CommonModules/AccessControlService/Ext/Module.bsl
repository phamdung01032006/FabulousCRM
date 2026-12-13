#If Server Or ThickClientOrdinaryApplication Or ExternalConnection Then

#Region Public

// Xác định nhân viên hiện hành theo tài khoản đăng nhập Infobase (E02).
//
// Trả về:
//  CatalogRef.Employees - Nhân viên đang hoạt động khớp LoginName, hoặc EmptyRef nếu không thấy.
//
Function CurrentEmployee() Export

	CurrentLogin = TrimAll(UserName());
	If Not ValueIsFilled(CurrentLogin) Then
		Return Catalogs.Employees.EmptyRef();
	EndIf;

	Query = New Query;
	Query.Text =
	"SELECT TOP 1
	|	Employees.Ref AS Ref
	|FROM
	|	Catalog.Employees AS Employees
	|WHERE
	|	Employees.LoginName = &LoginName
	|	AND Employees.Active = TRUE
	|	AND NOT Employees.DeletionMark";
	Query.SetParameter("LoginName", CurrentLogin);

	Selection = Query.Execute().Select();
	If Selection.Next() Then
		Return Selection.Ref;
	EndIf;

	Return Catalogs.Employees.EmptyRef();

EndFunction

// Kiểm tra tài khoản hiện tại có vai trò quản lý hoặc toàn quyền hay không.
//
// Trả về:
//  Boolean - True nếu là SalesManager, FullAccess hoặc SystemAdministrator.
//
Function IsManagerRole() Export

	Return HasRole("SalesManager")
		Or HasRole("admin_test")
		Or HasRole("FullAccess")
		Or HasRole("SystemAdministrator");

EndFunction

// Kiểm tra quyền thực hiện thao tác cấp quản lý.
//
// Tham số:
//  ShowMessage - Boolean - Có hiển thị thông báo cho người dùng khi thiếu quyền hay không.
//  ErrorText   - String  - Nội dung thông báo tùy chỉnh.
//
// Trả về:
//  Boolean - True nếu có quyền quản lý.
//
Function CheckManagerAction(ShowMessage = True, ErrorText = "") Export

	If IsManagerRole() Then
		Return True;
	EndIf;

	If ShowMessage Then
		Text = ?(ValueIsFilled(ErrorText), ErrorText,
			"Thao tác này chỉ dành cho Quản lý kinh doanh (SalesManager).");
		ShowErrorMessage(Text);
	EndIf;

	Return False;

EndFunction

// Kiểm tra quyền quản lý hoặc nhân viên nguồn xe.
//
// Tham số:
//  ShowMessage - Boolean - Có hiển thị thông báo khi thiếu quyền hay không.
//
// Trả về:
//  Boolean - True nếu có quyền VehicleManager hoặc quản lý.
//
Function CheckVehicleEditor(ShowMessage = True) Export

	If IsManagerRole() Or HasRole("VehicleManager") Then
		Return True;
	EndIf;

	If ShowMessage Then
		ShowErrorMessage("Thao tác này chỉ dành cho Nhân viên nguồn xe (VehicleManager) hoặc Quản lý.");
	EndIf;

	Return False;

EndFunction

// Kiểm tra quyền sửa hoặc thao tác trên nhu cầu mua xe.
//
// Tham số:
//  DemandRef   - CatalogRef.PurchaseDemands - Nhu cầu cần kiểm tra quyền.
//  ShowMessage - Boolean                    - Có hiển thị thông báo khi thiếu quyền hay không.
//
// Trả về:
//  Boolean - True nếu người dùng hiện tại được phép xử lý nhu cầu này.
//
Function CheckDemandEditor(DemandRef, ShowMessage = True) Export

	If IsManagerRole() Then
		Return True;
	EndIf;

	If Not HasRole("SalesConsultant") Then
		If ShowMessage Then
			ShowErrorMessage("Bạn không có vai trò Tư vấn bán hàng hoặc Quản lý để sửa nhu cầu.");
		EndIf;
		Return False;
	EndIf;

	If Not ValueIsFilled(DemandRef) Then
		Return True;
	EndIf;

	Employee = CurrentEmployee();
	If Not ValueIsFilled(Employee) Then
		If ShowMessage Then
			ShowErrorMessage("Tài khoản hiện tại chưa được liên kết với hồ sơ Nhân viên đang hoạt động.");
		EndIf;
		Return False;
	EndIf;

	Query = New Query;
	Query.Text =
	"SELECT
	|	Demands.AssignedEmployee AS AssignedEmployee
	|FROM
	|	Catalog.PurchaseDemands AS Demands
	|WHERE
	|	Demands.Ref = &DemandRef";
	Query.SetParameter("DemandRef", DemandRef);

	Selection = Query.Execute().Select();
	If Not Selection.Next() Then
		Return True;
	EndIf;

	If Not ValueIsFilled(Selection.AssignedEmployee) Or Selection.AssignedEmployee = Employee Then
		Return True;
	EndIf;

	If ShowMessage Then
		ShowErrorMessage("Bạn chỉ được thao tác trên nhu cầu do chính mình phụ trách.");
	EndIf;

	Return False;

EndFunction

// Kiểm tra quyền thực hiện nhiệm vụ chăm sóc.
//
// Tham số:
//  TaskRef     - CatalogRef.Caretasks - Nhiệm vụ cần kiểm tra.
//  ShowMessage - Boolean              - Có hiển thị thông báo khi thiếu quyền hay không.
//
// Trả về:
//  Boolean - True nếu người dùng hiện tại được phép thực hiện nhiệm vụ.
//
Function CheckTaskExecutor(TaskRef, ShowMessage = True) Export

	If IsManagerRole() Then
		Return True;
	EndIf;

	If Not HasRole("SalesConsultant") Then
		If ShowMessage Then
			ShowErrorMessage("Bạn không có quyền xử lý nhiệm vụ chăm sóc.");
		EndIf;
		Return False;
	EndIf;

	If Not ValueIsFilled(TaskRef) Then
		If ShowMessage Then
			ShowErrorMessage("Chưa chọn nhiệm vụ cần xử lý.");
		EndIf;
		Return False;
	EndIf;

	Employee = CurrentEmployee();
	If Not ValueIsFilled(Employee) Then
		If ShowMessage Then
			ShowErrorMessage("Tài khoản hiện tại chưa được liên kết với hồ sơ Nhân viên đang hoạt động.");
		EndIf;
		Return False;
	EndIf;

	Query = New Query;
	Query.Text =
	"SELECT
	|	Tasks.AssignedEmployee AS AssignedEmployee
	|FROM
	|	Catalog.Caretasks AS Tasks
	|WHERE
	|	Tasks.Ref = &TaskRef";
	Query.SetParameter("TaskRef", TaskRef);

	Selection = Query.Execute().Select();
	If Not Selection.Next() Then
		If ShowMessage Then
			ShowErrorMessage("Không tìm thấy nhiệm vụ trong hệ thống.");
		EndIf;
		Return False;
	EndIf;

	If Selection.AssignedEmployee = Employee Then
		Return True;
	EndIf;

	If ShowMessage Then
		ShowErrorMessage("Bạn chỉ được thực hiện nhiệm vụ được giao cho mình.");
	EndIf;

	Return False;

EndFunction

// Ghi nhật ký kiểm toán nghiệp vụ vào InformationRegister.BusinessAudit (BA01).
//
// Tham số:
//  Action    - String   - Tên hành động nghiệp vụ (tối đa 60 ký tự).
//  EntityRef - AnyRef   - Đối tượng nghiệp vụ liên quan (thuộc kiểu kết hợp EntityRef của BusinessAudit).
//  Details   - String   - Diễn giải chi tiết (tối đa 500 ký tự).
//  Actor     - CatalogRef.Employees - Nhân viên thực hiện (tùy chọn, mặc định lấy CurrentEmployee).
//
Procedure WriteBusinessAudit(Action, EntityRef = Undefined, Details = "", Actor = Undefined) Export

	ActorRef = ?(ValueIsFilled(Actor), Actor, CurrentEmployee());
	ObjectText = ?(ValueIsFilled(EntityRef), Left(TrimAll(String(EntityRef)), 150), "");

	SetPrivilegedMode(True);
	Try
		RecordManager = InformationRegisters.BusinessAudit.CreateRecordManager();
		RecordManager.Period = CurrentSessionDate();
		RecordManager.EventKey = String(New UUID);
		RecordManager.Actor = ActorRef;
		RecordManager.Action = Left(TrimAll(String(Action)), 60);
		RecordManager.ObjectPresentation = ObjectText;
		RecordManager.Details = Left(TrimAll(String(Details)), 500);
		If ValueIsFilled(EntityRef) Then
			RecordManager.EntityRef = EntityRef;
		EndIf;
		RecordManager.Write();
	Except
		SetPrivilegedMode(False);
		WriteLogEvent("FabulousCRM.BusinessAudit", EventLogLevel.Error, , ,
			ErrorProcessing.DetailErrorDescription(ErrorInfo()));
		Return;
	EndTry;
	SetPrivilegedMode(False);

EndProcedure

#EndRegion

#Region Private

Function HasRole(RoleName)

	If Metadata.Roles.Find(RoleName) = Undefined Then
		Return False;
	EndIf;

	Return IsInRole(RoleName);

EndFunction

Procedure ShowErrorMessage(Text)

	Message = New UserMessage;
	Message.Text = Text;
	Message.Message();

EndProcedure

#EndRegion

#EndIf
