#If Server Or ThickClientOrdinaryApplication Or ExternalConnection Then

#Region EventHandlers

// Kiểm tra dữ liệu nhân viên, chuẩn hóa và chống trùng LoginName (E01).
//
Procedure BeforeWrite(Cancel)

	If DataExchange.Load Then
		Return;
	EndIf;

	If Not ValueIsFilled(TrimAll(Description)) Then
		ShowFieldError("Description", "Vui lòng nhập họ tên nhân viên.");
		Cancel = True;
		Return;
	EndIf;

	NormalizedLogin = TrimAll(LoginName);
	LoginName = NormalizedLogin;

	If ValueIsFilled(NormalizedLogin) Then
		Query = New Query;
		Query.Text =
		"SELECT TOP 1
		|	Employees.Ref AS Ref,
		|	Employees.Description AS Description
		|FROM
		|	Catalog.Employees AS Employees
		|WHERE
		|	Employees.LoginName = &LoginName
		|	AND Employees.Ref <> &CurrentRef
		|	AND NOT Employees.DeletionMark";
		Query.SetParameter("LoginName", NormalizedLogin);
		Query.SetParameter("CurrentRef", Ref);

		Selection = Query.Execute().Select();
		If Selection.Next() Then
			ShowFieldError("LoginName", StrTemplate(
				"Tên đăng nhập '%1' đã được gán cho nhân viên %2.",
				NormalizedLogin, String(Selection.Description)));
			Cancel = True;
			Return;
		EndIf;
		If Not IsNew() And (Not Active Or Not CanOwnDemand) Then
    Query = New Query;
    Query.Text =
        "SELECT TOP 1
        |    Demands.Ref AS Ref
        |FROM
        |    Catalog.PurchaseDemands AS Demands
        |WHERE
        |    Demands.AssignedEmployee = &Emp
        |    AND NOT Demands.DeletionMark
        |    AND Demands.Stage NOT IN (VALUE(Enum.DemandStatus.Won), VALUE(Enum.DemandStatus.Lost))";
    Query.SetParameter("Emp", Ref);
    Selection = Query.Execute().Select();
    If Selection.Next() Then
        ShowFieldError("Active", "Nhân viên vẫn còn nhu cầu đang mở, hãy chuyển giao trước khi ngưng phân công.");
        Cancel = True;
        Return;
    		EndIf;
				EndIf; 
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

