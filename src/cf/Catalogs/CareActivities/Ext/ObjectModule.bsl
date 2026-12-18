#If Server Or ThickClientOrdinaryApplication Or ExternalConnection Then

#Region EventHandlers

// Tự động điền nhân viên và thời điểm khi tạo hoạt động chăm sóc.
//
Procedure Filling(FillingData, FillingText, StandardProcessing)

	If Not ValueIsFilled(Employee) Then
		Employee = AccessControlService.CurrentEmployee();
	EndIf;

	If Not ValueIsFilled(ActivityAt) Then
		ActivityAt = CurrentSessionDate();
	EndIf;

EndProcedure

// Kiểm tra dữ liệu lịch sử chăm sóc trước khi ghi (CA01).
//
Procedure BeforeWrite(Cancel)

	If DataExchange.Load Then
		Return;
	EndIf;

	If Not ValueIsFilled(Demand) Then
		ShowFieldError("Demand", "Vui lòng chọn Nhu cầu mua xe.");
		Cancel = True;
		Return;
	EndIf;

	If Not AccessControlService.CheckDemandEditor(Demand) Then
		Cancel = True;
		Return;
	EndIf;

	If Not ValueIsFilled(Employee) Then
		Employee = AccessControlService.CurrentEmployee();
	EndIf;

	If Not ValueIsFilled(ActivityAt) Then
		ActivityAt = CurrentSessionDate();
	EndIf;

	If Not ValueIsFilled(TrimAll(Result)) Then
		ShowFieldError("Result", "Vui lòng nhập nội dung kết quả tương tác.");
		Cancel = True;
		Return;
	EndIf;

	If ValueIsFilled(Task) Then
		TaskDemand = GetTaskDemand(Task);
		If TaskDemand <> Demand Then
			ShowFieldError("Task", "Nhiệm vụ được chọn không thuộc cùng Nhu cầu mua xe này.");
			Cancel = True;
			Return;
		EndIf;
	EndIf;

	If Not ValueIsFilled(TrimAll(Description)) Then
		Description = Left(StrTemplate("%1 - %2", String(Type), String(Demand)), 100);
	EndIf;

EndProcedure

// Tự động tạo hoặc cập nhật nhiệm vụ chăm sóc theo lịch liên hệ tiếp theo (CA02).
//
Procedure OnWrite(Cancel)

	If DataExchange.Load Then
		Return;
	EndIf;

	CustomerCareService.CreateFollowUpTask(Ref);

EndProcedure

#EndRegion

#Region Private

Function GetTaskDemand(TaskRef)

	Query = New Query;
	Query.Text =
	"SELECT
	|	Tasks.Demand AS Demand
	|FROM
	|	Catalog.Caretasks AS Tasks
	|WHERE
	|	Tasks.Ref = &TaskRef";
	Query.SetParameter("TaskRef", TaskRef);

	Selection = Query.Execute().Select();
	If Selection.Next() Then
		Return Selection.Demand;
	EndIf;

	Return Catalogs.PurchaseDemands.EmptyRef();

EndFunction

Procedure ShowFieldError(FieldName, Text)

	Message = New UserMessage;
	Message.Text = Text;
	Message.Field = FieldName;
	Message.SetData(ThisObject);
	Message.Message();

EndProcedure

#EndRegion

#EndIf
