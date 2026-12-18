&AtClient
Procedure StartTask(Command)
	If Modified Or Not ValueIsFilled(Object.Ref) Then
		If Not Write() Then
			Return;
		EndIf;
	EndIf;
	Notification = New NotifyDescription("StartTaskConfirmCallback", ThisObject);
	ShowQueryBox(Notification, "Bạn có chắc chắn muốn bắt đầu xử lý nhiệm vụ này không?", QuestionDialogMode.YesNo);
EndProcedure

&AtClient
Procedure StartTaskConfirmCallback(QuestionResult, AdditionalParameters) Export
	If QuestionResult = DialogReturnCode.Yes Then
		StartTaskAtServer();
	EndIf;
EndProcedure

&AtServer
Procedure StartTaskAtServer()
	If CustomerCareService.StartTask(Object.Ref) Then
		Read();
	EndIf;
EndProcedure

&AtClient
Procedure CompleteTask(Command)
	If Not ValueIsFilled(TrimAll(Object.Result)) Then
		ShowMessageBox(Undefined, "Vui lòng nhập Kết quả xử lý (Result) trước khi hoàn thành nhiệm vụ.");
		Return;
	EndIf;
	If Modified Or Not ValueIsFilled(Object.Ref) Then
		If Not Write() Then
			Return;
		EndIf;
	EndIf;
	Notification = New NotifyDescription("CompleteTaskConfirmCallback", ThisObject);
	ShowQueryBox(Notification, "Bạn có chắc chắn muốn đánh dấu hoàn thành nhiệm vụ này không?", QuestionDialogMode.YesNo);
EndProcedure

&AtClient
Procedure CompleteTaskConfirmCallback(QuestionResult, AdditionalParameters) Export
	If QuestionResult = DialogReturnCode.Yes Then
		CompleteTaskAtServer();
	EndIf;
EndProcedure

&AtServer
Procedure CompleteTaskAtServer()
	If CustomerCareService.CompleteTask(Object.Ref, Object.Result) Then
		Read();
	EndIf;
EndProcedure