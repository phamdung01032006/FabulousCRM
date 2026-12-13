#If Server Or ThickClientOrdinaryApplication Or ExternalConnection Then

#Region EventHandlers

// Tự động điền thông tin tiếp nhận mặc định khi tạo mới hồ sơ khách hàng trên giao diện.
//
Procedure Filling(FillingData, FillingText, StandardProcessing)

	If Not ValueIsFilled(CreatedAt) Then
		CreatedAt = CurrentSessionDate();
	EndIf;

	If Not ValueIsFilled(CreatedBy) Then
		CreatedBy = AccessControlService.CurrentEmployee();
	EndIf;

EndProcedure

// Chuẩn hóa số điện thoại, kiểm tra trùng và điền người/ngày tiếp nhận khi ghi (C02).
//
Procedure BeforeWrite(Cancel)

	If DataExchange.Load Then
		Return;
	EndIf;

	NormalizedPhone = NormalizePhoneNumber(Phone);
	If Not IsValidVietnamPhone(NormalizedPhone) Then
		ShowFieldError("Phone", "Số điện thoại không hợp lệ. Vui lòng nhập đủ 10 chữ số bắt đầu bằng 0 (ví dụ: 0912345678).");
		Cancel = True;
		Return;
	EndIf;

	Phone = NormalizedPhone;

	// Khóa bảng Customers trong giao dịch ghi để tránh hai nhân viên lưu trùng SĐT đồng thời
	Lock = New DataLock;
	LockItem = Lock.Add("Catalog.Customers");
	LockItem.Mode = DataLockMode.Exclusive;
	Lock.Lock();

	Duplicate = FindDuplicateCustomerByPhone(NormalizedPhone, Ref);
	If Duplicate <> Undefined Then
		ShowFieldError("Phone", StrTemplate(
			"Số điện thoại %1 đã thuộc về khách hàng %2 (%3).",
			NormalizedPhone, Duplicate.Description, Duplicate.Code));
		Cancel = True;
		Return;
	EndIf;

	If IsNew() Then
		If Not ValueIsFilled(CreatedAt) Then
			CreatedAt = CurrentSessionDate();
		EndIf;
		If Not ValueIsFilled(CreatedBy) Then
			CreatedBy = AccessControlService.CurrentEmployee();
		EndIf;
	EndIf;

EndProcedure

#EndRegion

#Region Private

Function NormalizePhoneNumber(RawPhone)

	Text = TrimAll(String(RawPhone));
	Text = StrReplace(Text, " ", "");
	Text = StrReplace(Text, "-", "");
	Text = StrReplace(Text, ".", "");
	Text = StrReplace(Text, "(", "");
	Text = StrReplace(Text, ")", "");
	Text = StrReplace(Text, "/", "");

	If StrStartsWith(Text, "+84") Then
		Text = "0" + Mid(Text, 4);
	ElsIf StrStartsWith(Text, "84") And StrLen(Text) >= 11 Then
		Text = "0" + Mid(Text, 3);
	EndIf;

	Return Text;

EndFunction

Function IsValidVietnamPhone(NormalizedPhone)

	If StrLen(NormalizedPhone) <> 10 Or Not StrStartsWith(NormalizedPhone, "0") Then
		Return False;
	EndIf;

	For Index = 1 To StrLen(NormalizedPhone) Do
		CharCode = CharCode(NormalizedPhone, Index);
		If CharCode < 48 Or CharCode > 57 Then
			Return False;
		EndIf;
	EndDo;

	Return True;

EndFunction

Function FindDuplicateCustomerByPhone(NormalizedPhone, CurrentRef)

	Query = New Query;
	Query.Text =
	"SELECT TOP 1
	|	Customers.Ref AS Ref,
	|	Customers.Code AS Code,
	|	Customers.Description AS Description
	|FROM
	|	Catalog.Customers AS Customers
	|WHERE
	|	Customers.Phone = &Phone
	|	AND Customers.Ref <> &CurrentRef
	|	AND NOT Customers.DeletionMark";
	Query.SetParameter("Phone", NormalizedPhone);
	Query.SetParameter("CurrentRef", CurrentRef);

	Selection = Query.Execute().Select();
	If Selection.Next() Then
		Result = New Structure;
		Result.Insert("Ref", Selection.Ref);
		Result.Insert("Code", Selection.Code);
		Result.Insert("Description", Selection.Description);
		Return Result;
	EndIf;

	Return Undefined;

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
