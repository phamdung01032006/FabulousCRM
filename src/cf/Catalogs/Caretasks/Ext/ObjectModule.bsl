#If Server Or ThickClientOrdinaryApplication Or ExternalConnection Then

#Region EventHandlers

// Điền trạng thái và thời điểm mặc định khi tạo nhiệm vụ.
//
Procedure Filling(FillingData, FillingText, StandardProcessing)

	If Not ValueIsFilled(Status) Then
		Status = Enums.TaskStatus.Pending;
	EndIf;

	If Not ValueIsFilled(CreatedAt) Then
		CreatedAt = CurrentSessionDate();
	EndIf;

EndProcedure

// Kiểm tra tính toàn vẹn dữ liệu nhiệm vụ chăm sóc khi ghi (T02).
//
Procedure BeforeWrite(Cancel)

	If DataExchange.Load Then
		Return;
	EndIf;

	If Not ValueIsFilled(Demand) Then
		ShowFieldError("Demand", "Vui lòng chọn Nhu cầu mua xe (Demand) cho nhiệm vụ.");
		Cancel = True;
		Return;
	EndIf;

	If Not ValueIsFilled(AssignedEmployee) Then
		ShowFieldError("AssignedEmployee", "Vui lòng chọn Nhân viên phụ trách nhiệm vụ.");
		Cancel = True;
		Return;
	EndIf;

	If Not ValueIsFilled(Reason) Then
		ShowFieldError("Reason", "Vui lòng chọn Lý do nhiệm vụ (Reason).");
		Cancel = True;
		Return;
	EndIf;

	If Not ValueIsFilled(Status) Then
		Status = Enums.TaskStatus.Pending;
	EndIf;

	If Not ValueIsFilled(CreatedAt) Then
		CreatedAt = CurrentSessionDate();
	EndIf;

	If ValueIsFilled(DueAt) And DueAt < CreatedAt Then
		ShowFieldError("DueAt", "Hạn xử lý (DueAt) không được trước thời điểm tạo (CreatedAt).");
		Cancel = True;
		Return;
	EndIf;

	If Status = Enums.TaskStatus.Completed Then
		If Not ValueIsFilled(TrimAll(Result)) Then
			ShowFieldError("Result", "Bắt buộc nhập Kết quả xử lý (Result) khi hoàn thành nhiệm vụ.");
			Cancel = True;
			Return;
		EndIf;
		If Not ValueIsFilled(CompletedAt) Then
			CompletedAt = CurrentSessionDate();
		EndIf;
	EndIf;

	If Not ValueIsFilled(TrimAll(Description)) Then
		Description = Left(StrTemplate("[%1] %2", String(Reason), String(Demand)), 100);
	EndIf;

EndProcedure

#EndRegion

#Region Private

Procedure ShowFieldError(FieldName, Text)

	Message = New UserMessage;
	Message.Text = Text;
	Message.Field = FieldName;
	Message.SetData(ThisObject);
	Message.Message();

EndProcedure

#EndRegion

#EndIf
